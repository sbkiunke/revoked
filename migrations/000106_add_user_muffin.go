package migrations

import (
	"revoked/util"

	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/migrations"
)

// Notes when an account last asked for a code that connects it in Muffin, so
// that Muffin only ever hears of accounts that did. Hidden: nobody needs it.
func init() {
	migrations.Register(func(app core.App) error {
		users, err := app.FindCollectionByNameOrId(util.Coll.Users)
		if err != nil {
			return err
		}
		if users.Fields.GetByName(util.Fields.User.MuffinAskedAt) != nil {
			return nil
		}
		users.Fields.Add(&core.DateField{Name: util.Fields.User.MuffinAskedAt, Hidden: true})
		return app.Save(users)
	}, func(app core.App) error {
		users, err := app.FindCollectionByNameOrId(util.Coll.Users)
		if err != nil {
			return err
		}
		users.Fields.RemoveByName(util.Fields.User.MuffinAskedAt)
		return app.Save(users)
	})
}
