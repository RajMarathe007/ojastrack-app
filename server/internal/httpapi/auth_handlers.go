package httpapi

import (
	"net/http"

	"github.com/gin-gonic/gin"
)

// credentials is the body of register and login.
type credentials struct {
	Email      string `json:"email"`
	Password   string `json:"password"`
	DeviceName string `json:"device_name"`
}

// refreshBody is the body of refresh and logout.
type refreshBody struct {
	RefreshToken string `json:"refresh_token"`
}

// register handles POST /v1/auth/register.
func (h *handler) register(c *gin.Context) {
	var body credentials
	if err := decodeJSON(c, &body, maxAuthBodyBytes); err != nil {
		fail(c, err)
		return
	}
	session, err := h.auth.Register(c.Request.Context(), body.Email, body.Password, body.DeviceName)
	if err != nil {
		fail(c, err)
		return
	}
	c.JSON(http.StatusCreated, session)
}

// login handles POST /v1/auth/login.
func (h *handler) login(c *gin.Context) {
	var body credentials
	if err := decodeJSON(c, &body, maxAuthBodyBytes); err != nil {
		fail(c, err)
		return
	}
	session, err := h.auth.Login(c.Request.Context(), body.Email, body.Password, body.DeviceName)
	if err != nil {
		fail(c, err)
		return
	}
	c.JSON(http.StatusOK, session)
}

// refresh handles POST /v1/auth/refresh.
func (h *handler) refresh(c *gin.Context) {
	var body refreshBody
	if err := decodeJSON(c, &body, maxAuthBodyBytes); err != nil {
		fail(c, err)
		return
	}
	session, err := h.auth.Refresh(c.Request.Context(), body.RefreshToken)
	if err != nil {
		fail(c, err)
		return
	}
	c.JSON(http.StatusOK, session)
}

// logout handles POST /v1/auth/logout. It answers 204 even for an unknown
// token, so the app can always forget its tokens and move on.
func (h *handler) logout(c *gin.Context) {
	var body refreshBody
	if err := decodeJSON(c, &body, maxAuthBodyBytes); err != nil {
		fail(c, err)
		return
	}
	if err := h.auth.Logout(c.Request.Context(), body.RefreshToken); err != nil {
		fail(c, err)
		return
	}
	c.Status(http.StatusNoContent)
}
