package httpapi

import (
	"errors"
	"fmt"
	"net/http"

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
}

func (e *apiError) Error() string { return e.code + ": " + e.message }

// Errors used by more than one handler or middleware.
var (
	errUnauthorized     = &apiError{http.StatusUnauthorized, "unauthorized", "Sign in again: the access token is missing, expired or invalid."}
	errRateLimited      = &apiError{http.StatusTooManyRequests, "rate_limited", "Too many requests. Wait a moment and try again."}
	errNotFound         = &apiError{http.StatusNotFound, "not_found", "There is no such endpoint."}
	errMethodNotAllowed = &apiError{http.StatusMethodNotAllowed, "method_not_allowed", "This endpoint does not accept that method."}
	errInternal         = &apiError{http.StatusInternalServerError, "internal_error", "Something went wrong on the server. Try again later."}
)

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
	c.AbortWithStatusJSON(apiErr.status, errorBody{Error: errorDetail{Code: apiErr.code, Message: apiErr.message}})
}

// toAPIError maps an error from this package, auth, syncer or store to the
// response the client gets. errors.Is and errors.As look through any
// wrapping, so "refresh: lock refresh token: ..." still matches.
func toAPIError(err error) *apiError {
	var (
		apiErr     *apiError
		validation *syncer.ValidationError
	)
	switch {
	case errors.As(err, &apiErr):
		return apiErr
	case errors.As(err, &validation):
		return &apiError{http.StatusBadRequest, validation.Code, validation.Message}

	case errors.Is(err, auth.ErrInvalidEmail):
		return &apiError{http.StatusBadRequest, "invalid_email", "Enter a valid email address."}
	case errors.Is(err, auth.ErrWeakPassword):
		return &apiError{http.StatusBadRequest, "weak_password",
			fmt.Sprintf("The password must be %d to %d bytes long.", auth.MinPasswordBytes, auth.MaxPasswordBytes)}
	case errors.Is(err, auth.ErrEmailTaken):
		return &apiError{http.StatusConflict, "email_taken", "An account with this email already exists."}
	case errors.Is(err, auth.ErrInvalidCredentials):
		return &apiError{http.StatusUnauthorized, "invalid_credentials", "The email or password is wrong."}
	case errors.Is(err, auth.ErrTokenReused):
		return &apiError{http.StatusUnauthorized, "token_reused", "This refresh token was already used, so the sign-in was ended. Sign in again."}
	case errors.Is(err, auth.ErrInvalidToken):
		return &apiError{http.StatusUnauthorized, "invalid_token", "The refresh token is unknown, expired or revoked. Sign in again."}
	case errors.Is(err, auth.ErrInvalidAccessToken):
		return errUnauthorized

	// Authenticated handlers only ever look up the signed-in user, so a
	// missing row means the account was deleted after the token was issued.
	case errors.Is(err, store.ErrNotFound):
		return errUnauthorized
	}
	return errInternal
}
