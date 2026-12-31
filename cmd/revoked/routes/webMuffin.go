package routes

import (
	"context"
	"net/http"

	"revoked/cmd/revoked/services"
	"revoked/util"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
)

// WebMuffinRoute lets a person connect their account in Muffin
// (docs/installation/muffin.md), on a web session:
//
//	GET    /muffin           the page
//	GET    /api/web/muffin   {connected}
//	POST   /api/web/muffin   -> {code, expiresAt, link}
//	DELETE /api/web/muffin   ends the connection
//
// Muffin gets the account's address and this server's version, and only after
// the person asked for a code. Entries and shares are never sent.
func WebMuffinRoute(app core.App) {
	app.OnServe().BindFunc(func(e *core.ServeEvent) error {
		e.Router.GET("/api/web/muffin", func(re *core.RequestEvent) error {
			s, ok := webMuffinPerson(re)
			if !ok {
				return nil
			}
			connected, err := services.TellMuffin(re.Request.Context(), app, s, re.Auth)
			if err != nil {
				return muffinUnreachable(app, re, err)
			}
			return re.JSON(http.StatusOK, map[string]any{"connected": connected})
		})
		e.Router.POST("/api/web/muffin", func(re *core.RequestEvent) error {
			s, ok := webMuffinPerson(re)
			if !ok {
				return nil
			}
			code, err := services.NewMuffinCode(re.Request.Context(), app, s, re.Auth)
			if err != nil {
				return muffinUnreachable(app, re, err)
			}
			return re.JSON(http.StatusOK, map[string]any{
				"code": code.Code, "expiresAt": code.ExpiresAt.UnixMilli(), "link": code.Link,
			})
		})
		e.Router.DELETE("/api/web/muffin", func(re *core.RequestEvent) error {
			s, ok := webMuffinPerson(re)
			if !ok {
				return nil
			}
			if err := services.LeaveMuffin(re.Request.Context(), app, s, re.Auth.Id); err != nil {
				return muffinUnreachable(app, re, err)
			}
			return re.NoContent(http.StatusNoContent)
		})

		s, on, err := util.Muffin()
		if err != nil {
			app.Logger().Warn("Connecting accounts to Muffin is off", "error", err)
		}
		if on {
			// A new version comes with a start.
			go tellMuffinAboutAll(app, s)
		}
		return e.Next()
	})

	app.OnRecordUpdate(util.Coll.Users).BindFunc(func(e *core.RecordEvent) error {
		renamed := e.Record.Email() != e.Record.Original().Email()
		if err := e.Next(); err != nil || !renamed {
			return err
		}
		tell := func() {
			go withMuffin(app, func(ctx context.Context, s util.MuffinSettings) error {
				user, err := app.FindRecordById(util.Coll.Users, e.Record.Id)
				if err != nil {
					return err
				}
				_, err = services.TellMuffin(ctx, app, s, user)
				return err
			})
		}
		if tx := e.App.TxInfo(); tx != nil {
			tx.OnComplete(func(err error) error {
				if err == nil {
					tell()
				}
				return err
			})
			return nil
		}
		tell()
		return nil
	})

	app.OnRecordAfterDeleteSuccess(util.Coll.Users).BindFunc(func(e *core.RecordEvent) error {
		id := e.Record.Id
		if !e.Record.GetDateTime(util.Fields.User.MuffinAskedAt).IsZero() {
			go withMuffin(app, func(ctx context.Context, s util.MuffinSettings) error {
				return services.LeaveMuffin(ctx, app, s, id)
			})
		}
		return e.Next()
	})
}

// webMuffinPerson is webVaultPerson on a server that works with Muffin.
func webMuffinPerson(re *core.RequestEvent) (util.MuffinSettings, bool) {
	s, on, _ := util.Muffin()
	if !on {
		return s, denyGate(re, http.StatusNotFound, &util.Errors.MuffinDisabled)
	}
	re.Response.Header().Set("Cache-Control", "no-store")
	return s, webVaultPerson(re)
}

func muffinUnreachable(app core.App, re *core.RequestEvent, err error) error {
	app.Logger().Warn("Muffin gave no answer", "error", err)
	return appErrorResponse(re, http.StatusBadGateway, &util.Errors.MuffinUnreachable)
}

func withMuffin(app core.App, work func(context.Context, util.MuffinSettings) error) {
	s, on, _ := util.Muffin()
	if !on {
		return
	}
	if err := work(context.Background(), s); err != nil {
		app.Logger().Warn("Muffin was not told", "error", err)
	}
}

func tellMuffinAboutAll(app core.App, s util.MuffinSettings) {
	users, err := app.FindAllRecords(util.Coll.Users, dbx.NewExp("[["+util.Fields.User.MuffinAskedAt+"]] != ''"))
	if err != nil {
		app.Logger().Warn("Muffin was not told", "error", err)
		return
	}
	for _, user := range users {
		if _, err := services.TellMuffin(context.Background(), app, s, user); err != nil {
			app.Logger().Warn("Muffin was not told", "error", err)
		}
	}
}
