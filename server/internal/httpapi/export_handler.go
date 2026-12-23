package httpapi

import (
	"bytes"
	"encoding/json"
	"net/http"
	"strconv"
	"time"

	"github.com/gin-gonic/gin"

	"github.com/RajMarathe007/ojastrack-app/server/internal/syncer"
)

// Limits on GET /v1/export. An export reads the whole account, up to the
// storage limit, so it is the most expensive request there is.
const (
	exportsPerMinute     = 3 // per user
	maxConcurrentExports = 2 // from everyone together

	// exportMinBytesPerSecond is the slowest download the export's
	// deadline allows for: 256 KB a second, a weak mobile connection.
	exportMinBytesPerSecond = 256 << 10
)

// exportTimeout is the deadline for one export of an account that may hold
// up to maxAccountBytes: a minute, plus the time to send that much at
// exportMinBytesPerSecond. For the default 100 MB that is under 8 minutes.
func exportTimeout(maxAccountBytes int64) time.Duration {
	return time.Minute + time.Duration(maxAccountBytes/exportMinBytesPerSecond)*time.Second
}

// export handles GET /v1/export: every record of the user, for their own
// copy. The body has the shape
//
//	{"exported_at": 1766455200, "records": [{"table": ..., "id": ...}, ...]}
//
// with each record in the shape of a pushed change.
//
// An account may hold up to its storage limit, 100 MB by default: more
// than the server can afford to build in memory for one answer. So the
// records are written out as they are read, a page at a time (see
// syncer.Export).
func (h *handler) export(c *gin.Context) {
	ctx := c.Request.Context()

	// The server's read and write timeouts suit ordinary requests, not a
	// download of many megabytes, so the export moves both to its own
	// deadline. (The read deadline matters too: when it passes, the
	// server takes the connection for dead and cancels the request.)
	// Not every ResponseWriter can do this, the tests' recorder cannot,
	// and then the server's own timeouts simply stay.
	if deadline, ok := ctx.Deadline(); ok {
		rc := http.NewResponseController(c.Writer)
		_ = rc.SetReadDeadline(deadline)
		_ = rc.SetWriteDeadline(deadline)
	}

	out := &exportWriter{c: c, exportedAt: h.now().Unix()}
	err := h.syncer.Export(ctx, currentUserID(c), out.record)
	if err == nil {
		err = out.finish()
	}
	if err == nil {
		return
	}
	if !out.started {
		fail(c, err) // nothing sent yet: an ordinary error response
		return
	}
	// Too late for an error response: the status and part of the body are
	// on their way. The body stays without its closing brackets, so the
	// client cannot take it for a whole export, and the error goes to the
	// log line.
	_ = c.Error(err)
	c.Abort()
}

// exportWriter writes the body of GET /v1/export one record at a time.
type exportWriter struct {
	c          *gin.Context
	exportedAt int64

	started bool         // whether the status and the start of the body are out
	count   int          // records written so far
	buf     bytes.Buffer // one record's JSON, reused for every record
	enc     *json.Encoder
}

// start sends the status, the headers and the start of the body, the first
// time it is called. It waits for the first record (or the end) so that an
// error before any, such as a deleted account, can still be an ordinary
// error response.
func (w *exportWriter) start() error {
	if w.started {
		return nil
	}
	w.started = true
	w.c.Header("Content-Type", "application/json; charset=utf-8")
	w.c.Status(http.StatusOK)
	_, err := w.c.Writer.WriteString(`{"exported_at":` + strconv.FormatInt(w.exportedAt, 10) + `,"records":[`)
	return err
}

// record writes one record, after a comma unless it is the first.
func (w *exportWriter) record(ch syncer.Change) error {
	if err := w.start(); err != nil {
		return err
	}
	if w.enc == nil {
		w.enc = json.NewEncoder(&w.buf)
		// As for the sync answer: no \u003c for <, and so on.
		w.enc.SetEscapeHTML(false)
	}
	w.buf.Reset()
	if w.count > 0 {
		w.buf.WriteByte(',')
	}
	if err := w.enc.Encode(ch); err != nil {
		return err
	}
	w.count++
	// Encode ends each value with a newline; leave it out, so the body is
	// the same compact JSON that encoding the whole answer at once gave.
	_, err := w.c.Writer.Write(bytes.TrimSuffix(w.buf.Bytes(), []byte("\n")))
	return err
}

// finish writes the end of the body, and its start first if there were no
// records at all.
func (w *exportWriter) finish() error {
	if err := w.start(); err != nil {
		return err
	}
	_, err := w.c.Writer.WriteString("]}")
	return err
}
