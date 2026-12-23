package httpapi

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"

	"github.com/gin-gonic/gin"

	"github.com/RajMarathe007/ojastrack-app/server/internal/syncer"
)

// Request body limits. Auth bodies only carry an email, a password and a
// device name.
//
// The sync limit is set by what the app sends. It pushes batches of at most
// 200 rows or about 1.5 MB (it counts each row's JSON plus 120 bytes for
// the rest of the change), and never a row over 1,000,000 bytes, so its
// largest body is a little over 1.5 MB. 2 MB leaves room for that and for
// one row of the server's own 1 MB limit, while keeping what each request
// can make the server hold small.
const (
	maxAuthBodyBytes = 64 << 10 // 64 KB
	maxSyncBodyBytes = 2 << 20  // 2 MB
)

// decodeJSON reads the request body into dst. The body must be a single JSON
// object of at most maxBytes. Unknown fields are ignored, so a newer app can
// send fields this server does not know yet.
func decodeJSON(c *gin.Context, dst any, maxBytes int64) error {
	// MaxBytesReader stops reading after maxBytes, so a huge body costs at
	// most that much memory before it is refused.
	body := http.MaxBytesReader(c.Writer, c.Request.Body, maxBytes)
	dec := json.NewDecoder(body)

	if err := dec.Decode(dst); err != nil {
		// A type that decodes itself may refuse its value for a reason
		// the client should hear as it is: syncer.Changes stops at the
		// first change too many with too_many_changes, which is more
		// useful than invalid_json.
		var validation *syncer.ValidationError
		if errors.As(err, &validation) {
			return validation
		}
		return decodeError(err, maxBytes)
	}
	// Anything after the object, as in {"a":1}{"b":2}, is a client bug
	// worth reporting rather than silently ignoring.
	if err := dec.Decode(&struct{}{}); !errors.Is(err, io.EOF) {
		if err == nil {
			return invalidJSON("The request body must hold a single JSON object.")
		}
		return decodeError(err, maxBytes)
	}
	return nil
}

// decodeError turns an error from the JSON decoder into the response the
// client gets.
func decodeError(err error, maxBytes int64) *apiError {
	var (
		tooLarge  *http.MaxBytesError
		syntaxErr *json.SyntaxError
		typeErr   *json.UnmarshalTypeError
	)
	switch {
	case errors.As(err, &tooLarge):
		return &apiError{status: http.StatusRequestEntityTooLarge, code: "body_too_large",
			message: fmt.Sprintf("The request body must be at most %s.", sizeText(maxBytes))}
	case errors.As(err, &syntaxErr):
		return invalidJSON(fmt.Sprintf("The request body is not valid JSON (at byte %d).", syntaxErr.Offset))
	case errors.As(err, &typeErr) && typeErr.Field != "":
		return invalidJSON(fmt.Sprintf("The field %q has the wrong type.", typeErr.Field))
	default:
		// An empty body, a body cut short, or a value that is not an
		// object, such as [] or "text".
		return invalidJSON("The request body must be a JSON object.")
	}
}

func invalidJSON(message string) *apiError {
	return &apiError{status: http.StatusBadRequest, code: "invalid_json", message: message}
}

// sizeText writes a byte count the way people say it: "64 KB", "8 MB".
func sizeText(n int64) string {
	if n >= 1<<20 {
		return fmt.Sprintf("%d MB", n>>20)
	}
	return fmt.Sprintf("%d KB", n>>10)
}
