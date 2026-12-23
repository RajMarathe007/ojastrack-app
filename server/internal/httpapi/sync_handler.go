package httpapi

import (
	"net/http"

	"github.com/gin-gonic/gin"

	"github.com/RajMarathe007/ojastrack-app/server/internal/syncer"
)

// maxSyncsInFlight is how many syncs the server works on at once, from
// everyone together, counted from the first byte of the body read to the
// last byte of the answer written. The syncer's own limit on transactions
// (syncer.MaxConcurrentSyncs) protects the database connections, but a
// sync uses memory before and after its transaction too: the body, up to
// 2 MB, decoded into changes; and the answer, which is built whole before
// it is sent and kept until a phone on a slow connection has taken it.
// Each sync can hold some 10 to 15 MB at its peak, so 8 of them stay far
// below the free instance's 512 MB. More are refused with 429 server_busy
// and Retry-After, which the app waits out.
const maxSyncsInFlight = 8

// sync handles POST /v1/sync, the only endpoint that moves data. See the
// syncer package for what happens inside.
func (h *handler) sync(c *gin.Context) {
	var req syncer.Request
	if err := decodeJSON(c, &req, maxSyncBodyBytes); err != nil {
		fail(c, err)
		return
	}
	res, err := h.syncer.Sync(c.Request.Context(), currentUserID(c), req)
	if err != nil {
		fail(c, err)
		return
	}
	// PureJSON, not JSON: c.JSON escapes <, > and & in strings, even inside
	// the rows' raw JSON, as \u003c and so on, six bytes for one. That is
	// meant for JSON pasted into HTML pages; the app parses it as JSON and
	// gets the same text either way, so the escapes would only make every
	// page bigger than its byte budget says. (U+2028 and U+2029 are still
	// escaped, with no way to turn it off; store.SizeOf counts them so.)
	c.PureJSON(http.StatusOK, res)
}
