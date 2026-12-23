package httpapi

import (
	"errors"
	"fmt"
	"math"
	"net/http"
	"strconv"
	"time"

	"github.com/gin-gonic/gin"

	"github.com/RajMarathe007/ojastrack-app/server/internal/auth"
	"github.com/RajMarathe007/ojastrack-app/server/internal/store"
	"github.com/RajMarathe007/ojastrack-app/server/internal/syncer"
)

// apiError is an error the client is meant to see: an HTTP status plus the
// contract's snake_case code and a human readable message.
type apiError struct {
	status  int
	code    string
	message string
	// retryAfter, when set, goes out as the Retry-After header in whole
	// seconds. The app treats a 429 with that header as "wait this long and
	// try again", and shows the message of any other error.
	retryAfter time.Duration
}

func (e *apiError) Error() string { return e.code + ": " + e.message }

// Errors used by more than one handler or middleware.
var (
	errUnauthorized     = &apiError{status: http.StatusUnauthorized, code: "unauthorized", message: "Sign in again: the access token is missing, expired or invalid."}
	errNotFound         = &apiError{status: http.StatusNotFound, code: "not_found", message: "There is no such endpoint."}
	errMethodNotAllowed = &apiError{status: http.StatusMethodNotAllowed, code: "method_not_allowed", message: "This endpoint does not accept that method."}
	errInternal         = &apiError{status: http.StatusInternalServerError, code: "internal_error", message: "Something went wrong on the server. Try again later."}

	// A second sync of the same account while one is running. The first
	// one is usually done within a second.
	errSyncInProgress = &apiError{status: http.StatusTooManyRequests, code: "sync_in_progress",
		message: "Another sync of this account is still running. Try again in a moment.", retryAfter: time.Second}
	// Every place for a sync in flight was taken when the request came
	// (maxSyncsInFlight), or every slot for a sync's database transaction
	// stayed taken while it waited for one (syncer.ErrBusy).
	errSyncBusy = &apiError{status: http.StatusTooManyRequests, code: "server_busy",
		message: "The server is busy with other syncs. Try again in a moment.", retryAfter: 2 * time.Second}

	// A second export of the same account while one is running, or a
	// third export from anyone while two are.
	errExportInProgress = &apiError{status: http.StatusTooManyRequests, code: "export_in_progress",
		message: "An export of this account is still running. Wait for it to finish.", retryAfter: 10 * time.Second}
	errExportBusy = &apiError{status: http.StatusTooManyRequests, code: "server_busy",
		message: "The server is busy with other exports. Try again in a moment.", retryAfter: 10 * time.Second}

	// Every password hashing slot stayed taken: other sign-ins are being
	// checked, a couple of seconds each.
	errAuthBusy = &apiError{status: http.StatusTooManyRequests, code: "server_busy",
		message: "The server is busy checking other sign-ins. Try again in a few seconds.", retryAfter: 5 * time.Second}
)

// rateLimited is the answer to a request over its rate limit; wait is how
// long until the next one would pass.
func rateLimited(wait time.Duration) *apiError {
	return &apiError{status: http.StatusTooManyRequests, code: "rate_limited",
		message: "Too many requests. Wait a moment and try again.", retryAfter: wait}
}

// errorBody is the JSON shape of every error response:
// {"error": {"code": "...", "message": "..."}}.
type errorBody struct {
	Error errorDetail `json:"error"`
}

type errorDetail struct {
	Code    string `json:"code"`
	Message string `json:"message"`
}

// fail ends the request with err in the contract's error shape. It is the
// only place that writes error responses, so every error looks the same.
//
// Handlers pass along whatever error they got; toAPIError decides what the
// client sees. Anything unexpected becomes a 500 with a generic message,
// and the real error is attached to the request so the log line shows it.
func fail(c *gin.Context, err error) {
	apiErr := toAPIError(err)
	if apiErr.status >= http.StatusInternalServerError {
		_ = c.Error(err) // read by logRequests
	}
	if apiErr.retryAfter > 0 {
		// Whole seconds, rounded up, and at least one: "Retry-After: 0"
		// would invite the client to try again at once.
		seconds := max(1, int(math.Ceil(apiErr.retryAfter.Seconds())))
		c.Header("Retry-After", strconv.Itoa(seconds))
	}
	c.AbortWithStatusJSON(apiErr.status, errorBody{Error: errorDetail{Code: apiErr.code, Message: apiErr.message}})
}

// toAPIError maps an error from this package, auth, syncer or store to the
// response the client gets. errors.Is and errors.As look through any
// wrapping, so "refresh: lock refresh token: ..." still matches.
func toAPIError(err error) *apiError {
	var (
		apiErr     *apiError
		validation *syncer.ValidationError
		quota      *syncer.QuotaError
	)
	switch {
	case errors.As(err, &apiErr):
		return apiErr
	case errors.As(err, &validation):
		return &apiError{status: http.StatusBadRequest, code: validation.Code, message: validation.Message}
	case errors.As(err, &quota):
		// The app shows this message as it is, and does not retry: the
		// same push would be refused again.
		return &apiError{status: http.StatusRequestEntityTooLarge, code: "quota_exceeded",
			message: fmt.Sprintf("These changes would take this account past its storage limit of %s on the server, so they were not saved. The server's MAX_ACCOUNT_BYTES setting can raise the limit.", sizeText(quota.Limit))}
	case errors.Is(err, syncer.ErrBusy):
		return errSyncBusy

	case errors.Is(err, auth.ErrInvalidEmail):
		return &apiError{status: http.StatusBadRequest, code: "invalid_email", message: "Enter a valid email address."}
	case errors.Is(err, auth.ErrWeakPassword):
		return &apiError{status: http.StatusBadRequest, code: "weak_password",
			message: fmt.Sprintf("The password must be %d to %d bytes long.", auth.MinPasswordBytes, auth.MaxPasswordBytes)}
	case errors.Is(err, auth.ErrEmailTaken):
		return &apiError{status: http.StatusConflict, code: "email_taken", message: "An account with this email already exists."}
	case errors.Is(err, auth.ErrInvalidCredentials):
		return &apiError{status: http.StatusUnauthorized, code: "invalid_credentials", message: "The email or password is wrong."}
	case errors.Is(err, auth.ErrTokenReused):
		return &apiError{status: http.StatusUnauthorized, code: "token_reused", message: "This refresh token was already used, so the sign-in was ended. Sign in again."}
	case errors.Is(err, auth.ErrInvalidToken):
		return &apiError{status: http.StatusUnauthorized, code: "invalid_token", message: "The refresh token is unknown, expired or revoked. Sign in again."}
	case errors.Is(err, auth.ErrInvalidAccessToken):
		return errUnauthorized
	case errors.Is(err, auth.ErrBusy):
		return errAuthBusy

	// Authenticated handlers only ever look up the signed-in user, so a
	// missing row means the account was deleted after the token was issued.
	case errors.Is(err, store.ErrNotFound):
		return errUnauthorized
	}
	return errInternal
}
