package services

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"slices"
	"sync"
	"time"

	"revoked/util"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
)

// A family is the list an operator publishes of their own apps. An app on it
// may ask for one more ID for a person, the same in every app of the family,
// and the person decides. Belonging takes both sides: the list names the app,
// and the app asks for the family.
const (
	familyPath       = "/.well-known/revoked-family.json"
	familyMaxMembers = 20
	familyMaxBytes   = 16 << 10
	familyTimeout    = 5 * time.Second
	familyTTL        = time.Hour
	// A list that could not be read is not asked for at every sign-in.
	familyRetry = time.Minute
	familyMax   = 500
)

type familyList struct {
	members []string
	until   time.Time
}

var (
	familiesMu sync.Mutex
	families   = map[string]familyList{}
)

// FamilyMembers are the origins on the list family publishes, or none when it
// cannot be read or breaks the rules. Never an error: the sign-in works
// without it.
func FamilyMembers(ctx context.Context, family string) []string {
	now := time.Now()
	familiesMu.Lock()
	known, ok := families[family]
	familiesMu.Unlock()
	if ok && now.Before(known.until) {
		return known.members
	}
	members := fetchFamily(ctx, family)
	ttl := familyTTL
	if members == nil {
		ttl = familyRetry
	}
	familiesMu.Lock()
	defer familiesMu.Unlock()
	for k, f := range families {
		if now.After(f.until) {
			delete(families, k)
		}
	}
	if len(families) < familyMax {
		families[family] = familyList{members: members, until: now.Add(ttl)}
	}
	return members
}

// ForgetFamilies empties what FamilyMembers keeps. For tests.
func ForgetFamilies() {
	familiesMu.Lock()
	defer familiesMu.Unlock()
	clear(families)
}

func fetchFamily(ctx context.Context, family string) []string {
	// The address is the service's word, so it is fetched like any callback:
	// public addresses only, and no redirects.
	ctx, cancel := context.WithTimeout(ctx, familyTimeout)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, family+familyPath, nil)
	if err != nil {
		return nil
	}
	req.Header.Set("Accept", "application/json")
	resp, err := util.NewSafeCallbackClient(familyTimeout).Do(req)
	if err != nil {
		return nil
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil
	}
	raw, err := io.ReadAll(io.LimitReader(resp.Body, familyMaxBytes+1))
	if err != nil || len(raw) > familyMaxBytes {
		return nil
	}
	var list struct {
		Version int      `json:"version"`
		Members []string `json:"members"`
	}
	if json.Unmarshal(raw, &list) != nil || list.Version != 1 ||
		len(list.Members) == 0 || len(list.Members) > familyMaxMembers {
		return nil
	}
	for _, m := range list.Members {
		if origin, ok := util.NormalizeOrigin(m); !ok || origin != m {
			return nil
		}
	}
	return list.Members
}

// FamilyOpen reports whether a service with this row may be given the ID of
// family. One that got a new ID of its own never is, since the shared ID would
// tell it who came back. And a service only ever learns one family's ID:
// another would survive the replacing of the first.
func FamilyOpen(row *core.Record, family string) bool {
	if row == nil {
		return true
	}
	f := util.Fields.SignIn
	given := row.GetString(f.Family)
	return !row.GetBool(f.FamilyWithheld) && (given == "" || given == family)
}

// FamilyOffer is what the consent screen says about the family a service asks
// for, or nil when there is nothing to offer.
func FamilyOffer(ctx context.Context, row *core.Record, family, clientID string) map[string]any {
	if family == "" || !FamilyOpen(row, family) {
		return nil
	}
	members := FamilyMembers(ctx, family)
	if !slices.Contains(members, clientID) {
		return nil
	}
	return map[string]any{
		"origin":  family,
		"members": members,
		"shared":  row != nil && row.GetBool(util.Fields.SignIn.FamilyShared),
	}
}

func findFamily(app core.App, userID, workspace, family string) *core.Record {
	f := util.Fields.SignInFamily
	row, err := app.FindFirstRecordByFilter(util.Coll.SignInFamilies,
		f.User+" = {:u} && "+f.Workspace+" = {:w} && "+f.Family+" = {:f}",
		dbx.Params{"u": userID, "w": workspace, "f": family})
	if err != nil {
		return nil
	}
	return row
}

// FamilyClaim is the ID a person has in all apps of family, from one of their
// workspaces.
func FamilyClaim(app core.App, userID, workspace, family string, secret []byte) map[string]any {
	version := 0
	if row := findFamily(app, userID, workspace, family); row != nil {
		version = row.GetInt(util.Fields.SignInFamily.Version)
	}
	return map[string]any{
		"id":  family,
		"sub": util.FamilySubject(secret, userID, workspace, family, version),
	}
}

// DisconnectFamily gives the person new IDs in every app that got the shared
// ID along with row's: all are disconnected, and the shared ID is replaced.
// They may be given the new one, which none of them can tie to the old.
func DisconnectFamily(app core.App, row *core.Record) error {
	s := util.Fields.SignIn
	user, workspace, family := row.GetString(s.User), row.GetString(s.Workspace), row.GetString(s.Family)
	return app.RunInTransaction(func(tx core.App) error {
		rows, err := tx.FindAllRecords(util.Coll.SignIns,
			dbx.HashExp{s.User: user, s.Workspace: workspace, s.Family: family})
		if err != nil {
			return err
		}
		for _, r := range rows {
			if err := DisconnectSignIn(tx, r, true); err != nil {
				return err
			}
			r.Set(s.FamilyWithheld, false)
			if err := tx.Save(r); err != nil {
				return err
			}
		}
		f := util.Fields.SignInFamily
		version := findFamily(tx, user, workspace, family)
		if version == nil {
			col, err := tx.FindCollectionByNameOrId(util.Coll.SignInFamilies)
			if err != nil {
				return err
			}
			version = core.NewRecord(col)
			version.Set(f.User, user)
			version.Set(f.Workspace, workspace)
			version.Set(f.Family, family)
		}
		version.Set(f.Version, version.GetInt(f.Version)+1)
		return tx.Save(version)
	})
}
