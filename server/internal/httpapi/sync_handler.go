package httpapi

import (
	"net/http"

	"github.com/gin-gonic/gin"

	"github.com/RajMarathe007/ojastrack-app/server/internal/syncer"
)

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
	c.JSON(http.StatusOK, res)
}
