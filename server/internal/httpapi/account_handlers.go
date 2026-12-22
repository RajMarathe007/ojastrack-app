package httpapi

import (
	"net/http"

	"github.com/gin-gonic/gin"

	"github.com/RajMarathe007/ojastrack-app/server/internal/syncer"
)

// healthz handles GET /healthz. It does not touch the database on purpose:
// Render calls it every few seconds, and a check that queried Neon would
// keep the free database awake around the clock. It answers whether the
// server is up, nothing more.
func (h *handler) healthz(c *gin.Context) {
	c.JSON(http.StatusOK, gin.H{"status": "ok", "time": h.now().Unix()})
}

// meResponse is the body of GET /v1/me.
type meResponse struct {
	ID         string `json:"id"`
	Email      string `json:"email"`
	CreatedAt  int64  `json:"created_at"`
	Records    int64  `json:"records"`
	LastSyncAt *int64 `json:"last_sync_at"` // null until the first sync
}

// me handles GET /v1/me. It is two plain reads, so it calls the store
// directly: there is no rule to apply in between.
func (h *handler) me(c *gin.Context) {
	ctx, userID := c.Request.Context(), currentUserID(c)
	user, err := h.store.UserByID(ctx, userID)
	if err != nil {
		fail(c, err)
		return
	}
	records, err := h.store.CountRecords(ctx, userID)
	if err != nil {
		fail(c, err)
		return
	}

	resp := meResponse{ID: user.ID, Email: user.Email, CreatedAt: user.CreatedAt.Unix(), Records: records}
	if user.LastSyncAt != nil {
		at := user.LastSyncAt.Unix()
		resp.LastSyncAt = &at
	}
	c.JSON(http.StatusOK, resp)
}

// deleteMe handles DELETE /v1/me: the account, its refresh tokens and all
// its records are deleted.
func (h *handler) deleteMe(c *gin.Context) {
	if err := h.store.DeleteUser(c.Request.Context(), currentUserID(c)); err != nil {
		fail(c, err)
		return
	}
	c.Status(http.StatusNoContent)
}

// exportResponse is the body of GET /v1/export.
type exportResponse struct {
	ExportedAt int64           `json:"exported_at"`
	Records    []syncer.Change `json:"records"`
}

// export handles GET /v1/export: every record of the user, for their own
// copy.
func (h *handler) export(c *gin.Context) {
	records, err := h.syncer.Export(c.Request.Context(), currentUserID(c))
	if err != nil {
		fail(c, err)
		return
	}
	c.JSON(http.StatusOK, exportResponse{ExportedAt: h.now().Unix(), Records: records})
}
