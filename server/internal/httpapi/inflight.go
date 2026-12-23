package httpapi

import (
	"sync"

	"github.com/gin-gonic/gin"
)

// keyedLocks lets one request per key, such as a user id, run at a time.
// Unlike a sync.Mutex it never waits: a second request for a key that is
// taken is refused at once, so it holds no goroutine, no memory and, above
// all, no database connection while the first one runs.
//
// The locks live in this process's memory. That is enough because the
// server runs as a single instance; with several, each would have its own.
type keyedLocks struct {
	mu   sync.Mutex // guards held
	held map[string]struct{}
}

func newKeyedLocks() *keyedLocks {
	return &keyedLocks{held: make(map[string]struct{})}
}

// tryLock takes key's lock and reports true, or reports false when another
// request holds it.
func (l *keyedLocks) tryLock(key string) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	if _, taken := l.held[key]; taken {
		return false
	}
	l.held[key] = struct{}{}
	return true
}

// unlock gives key's lock back. The map only ever holds the keys of
// requests in flight, so it needs no cleaning.
func (l *keyedLocks) unlock(key string) {
	l.mu.Lock()
	defer l.mu.Unlock()
	delete(l.held, key)
}

// oneAtATime is middleware that lets one request per key through at a time
// and answers the others with refused. keyOf picks the key, such as the
// signed-in user.
func oneAtATime(locks *keyedLocks, keyOf func(*gin.Context) string, refused *apiError) gin.HandlerFunc {
	return func(c *gin.Context) {
		key := keyOf(c)
		if !locks.tryLock(key) {
			fail(c, refused)
			return
		}
		// Deferred, so the lock is given back even if the handler panics.
		defer locks.unlock(key)
		c.Next()
	}
}

// atMost is middleware that lets at most n requests through at once, from
// everyone together, and answers the rest with refused.
//
// The buffered channel is a counting semaphore: sending takes one of its n
// places, receiving gives one back, and a send with no place left would
// block, which the select's default case turns into "refuse".
func atMost(n int, refused *apiError) gin.HandlerFunc {
	slots := make(chan struct{}, n)
	return func(c *gin.Context) {
		select {
		case slots <- struct{}{}:
			defer func() { <-slots }()
			c.Next()
		default:
			fail(c, refused)
		}
	}
}
