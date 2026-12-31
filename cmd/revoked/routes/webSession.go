package routes

import (
	"net/http"
	"strings"

	"revoked/cmd/revoked/services"
	"revoked/util"

	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/hook"
)

// passkeySessionWeb is the `session` a page asks for at sign-in to get a web
// session instead of the app's.
const passkeySessionWeb = "web"

const (
	// ctxWantsWebSession marks a sign-in that is to end in a web session.
	ctxWantsWebSession = "revokedWantsWebSession"
	// ctxWebSession marks a request made with one.
	ctxWebSession = "revokedWebSession"
)

// BindWebSession adds the session the web vault and the Muffin page run on. It lasts
// util.WebSessionTTL, cannot be renewed, and is good for the routes of those
// pages and nothing else: not for the collections, not for adding a passkey,
// not for approving a service. A route has to be listed in webSessionReaches
// to be reachable at all.
func BindWebSession(app core.App) {
	app.OnRecordAuthRequest(util.Coll.Users).BindFunc(func(e *core.RecordAuthRequestEvent) error {
		if e.Record != nil && e.RequestEvent.Get(ctxWantsWebSession) == true {
			token, err := services.NewWebSessionToken(e.Record)
			if err != nil {
				return e.InternalServerError("Failed to start the session", err)
			}
			e.Token = token
		}
		return e.Next()
	})

	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		se.Router.Bind(&hook.Handler[*core.RequestEvent]{
			Id: "revokedWebSession",
			// Before the auth loaders: they leave a request alone that
			// already knows who is asking.
			Priority: apis.DefaultLoadAuthTokenMiddlewarePriority - 1,
			Func: func(e *core.RequestEvent) error {
				token := services.BearerToken(e.Request.Header.Get("Authorization"))
				if !services.IsWebSessionToken(token) {
					return e.Next()
				}
				user, err := services.FindWebSessionUser(app, token)
				if err != nil {
					return appErrorResponse(e, http.StatusUnauthorized, &util.Errors.NotAuthenticated)
				}
				if !webSessionReaches(e.Request.URL.Path) {
					return appErrorResponse(e, http.StatusForbidden, &util.Errors.WebSessionLimited)
				}
				e.Auth = user
				e.Set(ctxWebSession, true)
				return e.Next()
			},
		})
		return se.Next()
	})
}

func webSessionReaches(path string) bool {
	return strings.HasPrefix(path, "/api/web/") ||
		path == "/api/approvals/begin" || path == "/api/approvals/finish"
}

// isWebSession reports whether the request was made with a web session.
func isWebSession(re *core.RequestEvent) bool {
	return re.Get(ctxWebSession) == true
}

// passkeyAuthResponse ends a passkey sign-in: with the app's session, or with
// a web session and when it expires.
func passkeyAuthResponse(re *core.RequestEvent, account *core.Record, meta map[string]any, web bool) error {
	if web {
		re.Set(ctxWantsWebSession, true)
		meta["expiresIn"] = int(util.WebSessionTTL.Seconds())
	}
	return apis.RecordAuthResponse(re, account, "passkey", meta)
}
