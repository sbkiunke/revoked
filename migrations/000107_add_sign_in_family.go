package migrations

import (
	"revoked/util"

	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/migrations"
)

// The ID the apps of one operator may share for a person: which family a
// service was given it for, whether it was last agreed to, and whether it is
// kept from the service for good. signInFamilies counts how often the person
// had that ID replaced; nobody reads it, so it has no rules.
func init() {
	migrations.Register(func(app core.App) error {
		signIns, err := app.FindCollectionByNameOrId(util.Coll.SignIns)
		if err != nil {
			return err
		}
		s := util.Fields.SignIn
		if signIns.Fields.GetByName(s.Family) == nil {
			signIns.Fields.Add(
				&core.TextField{Name: s.Family, Max: 255},
				&core.BoolField{Name: s.FamilyShared},
				&core.BoolField{Name: s.FamilyWithheld},
			)
			if err := app.Save(signIns); err != nil {
				return err
			}
		}
		if existing, _ := app.FindCollectionByNameOrId(util.Coll.SignInFamilies); existing != nil {
			return nil
		}
		users, err := app.FindCollectionByNameOrId(util.Coll.Users)
		if err != nil {
			return err
		}
		workspaces, err := app.FindCollectionByNameOrId(util.Coll.Workspaces)
		if err != nil {
			return err
		}
		f := util.Fields.SignInFamily
		families := core.NewBaseCollection(util.Coll.SignInFamilies)
		families.Fields.Add(
			&core.RelationField{Name: f.User, CollectionId: users.Id, Required: true, MaxSelect: 1, CascadeDelete: true},
			&core.RelationField{Name: f.Workspace, CollectionId: workspaces.Id, Required: true, MaxSelect: 1, CascadeDelete: true},
			&core.TextField{Name: f.Family, Required: true, Max: 255},
			&core.NumberField{Name: f.Version, OnlyInt: true},
		)
		families.AddIndex("idxSignInFamilies", true, f.User+", "+f.Workspace+", "+f.Family, "")
		return app.Save(families)
	}, func(app core.App) error {
		if families, err := app.FindCollectionByNameOrId(util.Coll.SignInFamilies); err == nil {
			if err := app.Delete(families); err != nil {
				return err
			}
		}
		signIns, err := app.FindCollectionByNameOrId(util.Coll.SignIns)
		if err != nil {
			return err
		}
		s := util.Fields.SignIn
		for _, name := range []string{s.Family, s.FamilyShared, s.FamilyWithheld} {
			signIns.Fields.RemoveByName(name)
		}
		return app.Save(signIns)
	})
}
