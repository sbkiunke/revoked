package migrations

import (
	"revoked/util"

	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/migrations"
)

// The keys of a sign-in share whose entries the service may change, as the
// person allowed. Empty on every other link.
func init() {
	migrations.Register(func(app core.App) error {
		links, err := app.FindCollectionByNameOrId(util.Coll.Links)
		if err != nil {
			return err
		}
		if links.Fields.GetByName(util.Fields.Link.WriteKeys) != nil {
			return nil
		}
		links.Fields.Add(&core.JSONField{Name: util.Fields.Link.WriteKeys, MaxSize: 10000})
		return app.Save(links)
	}, func(app core.App) error {
		links, err := app.FindCollectionByNameOrId(util.Coll.Links)
		if err != nil {
			return err
		}
		links.Fields.RemoveByName(util.Fields.Link.WriteKeys)
		return app.Save(links)
	})
}
