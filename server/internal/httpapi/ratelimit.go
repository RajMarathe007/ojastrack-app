package httpapi

import (
	"net/netip"
	"sync"
	"time"

	"github.com/gin-gonic/gin"
	"golang.org/x/time/rate"
)

// Rate limits from the API contract.
const (
	authRequestsPerMinute = 10  // per IP address, for /v1/auth/*
	syncRequestsPerMinute = 120 // per user, for /v1/sync
)

// limiterIdleTime is how long a key's limiter is kept after its last
// request. Every bucket here refills completely within a minute, and a full
// bucket behaves exactly like a new one, so dropping it after that loses
// nothing.
const limiterIdleTime = time.Minute

// keyedLimiter keeps one token bucket per key, such as an IP address or a
// user id. Each bucket holds perMinute tokens and refills at perMinute a
// minute: a burst of perMinute requests passes at once, and after that one
// request every 60/perMinute seconds.
type keyedLimiter struct {
	perMinute int
	now       func() time.Time

	mu        sync.Mutex // guards the fields below
	buckets   map[string]*bucket
	lastSweep time.Time
}

type bucket struct {
	limiter  *rate.Limiter
	lastSeen time.Time
}

func newKeyedLimiter(perMinute int, now func() time.Time) *keyedLimiter {
	return &keyedLimiter{
		perMinute: perMinute,
		now:       now,
		buckets:   make(map[string]*bucket),
		lastSweep: now(),
	}
}

// allow reports whether a request for key may go ahead now. When it may
// not, it also returns how long to wait before the next one would pass.
func (l *keyedLimiter) allow(key string) (bool, time.Duration) {
	now := l.now()

	l.mu.Lock()
	defer l.mu.Unlock()

	l.sweep(now)
	b, ok := l.buckets[key]
	if !ok {
		limit := rate.Every(time.Minute / time.Duration(l.perMinute))
		b = &bucket{limiter: rate.NewLimiter(limit, l.perMinute)}
		l.buckets[key] = b
	}
	b.lastSeen = now

	// Reserve a token, and give it back if it would only be ready later:
	// this request is refused, not queued.
	r := b.limiter.ReserveN(now, 1)
	if delay := r.DelayFrom(now); delay > 0 {
		r.CancelAt(now)
		return false, delay
	}
	return true, 0
}

// sweep drops the buckets of keys that have been quiet for limiterIdleTime,
// at most once per limiterIdleTime, so the map does not grow with every IP
// address that ever called. Sweeping during requests avoids a background
// goroutine that would need stopping. The caller holds l.mu.
func (l *keyedLimiter) sweep(now time.Time) {
	if now.Sub(l.lastSweep) < limiterIdleTime {
		return
	}
	for key, b := range l.buckets {
		if now.Sub(b.lastSeen) >= limiterIdleTime {
			delete(l.buckets, key)
		}
	}
	l.lastSweep = now
}

// rateLimit is middleware that refuses requests over l's limit with 429 and
// a Retry-After header in whole seconds. keyOf picks the key: the client's
// IP address or the signed-in user.
func rateLimit(l *keyedLimiter, keyOf func(*gin.Context) string) gin.HandlerFunc {
	return func(c *gin.Context) {
		ok, wait := l.allow(keyOf(c))
		if !ok {
			fail(c, rateLimited(wait))
			return
		}
		c.Next()
	}
}

// clientIP is the rate limit key for requests that are not signed in: the
// client's address, as networkKey has it.
func clientIP(c *gin.Context) string { return networkKey(c.ClientIP()) }

// networkKey returns an IPv4 address as it is, and for an IPv6 address the
// /64 network it belongs to, such as "2001:db8:1:2::/64". An internet
// provider usually gives each IPv6 customer a whole /64, 2^64 addresses,
// so a limit per IPv6 address would let one person use a fresh address,
// and a fresh bucket, for every request. Anything that does not parse as
// an address is returned unchanged.
func networkKey(ip string) string {
	addr, err := netip.ParseAddr(ip)
	if err != nil {
		return ip
	}
	addr = addr.Unmap() // ::ffff:192.0.2.1 is the IPv4 address 192.0.2.1
	if addr.Is4() {
		return addr.String()
	}
	prefix, err := addr.WithZone("").Prefix(64)
	if err != nil {
		return ip
	}
	return prefix.String()
}
