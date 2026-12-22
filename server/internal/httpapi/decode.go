package httpapi

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"

	"github.com/gin-gonic/gin"
)

// Request body limits. The sync limit is the contract's; auth bodies only
// carry an email, a password and a device name.
const (
	maxAuthBodyBytes = 64 << 10 // 64 KB
	maxSyncBodyBytes = 8 << 20  // 8 MB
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
		return &apiError{http.StatusRequestEntityTooLarge, "body_too_large",
			fmt.Sprintf("The request body must be at most %s.", sizeText(maxBytes))}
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
	return &apiError{http.StatusBadRequest, "invalid_json", message}
}

// sizeText writes a byte count the way people say it: "64 KB", "8 MB".
func sizeText(n int64) string {
	if n >= 1<<20 {
		return fmt.Sprintf("%d MB", n>>20)
	}
	return fmt.Sprintf("%d KB", n>>10)
}
