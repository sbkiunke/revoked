package tests

import (
	"net/http"
	"testing"

	"revoked/cmd/revoked/services"
	"revoked/tests/testutils"
	"revoked/util"
)

// TestSignInEntriesChangedByTheService covers a service that keeps an entry
// current in both directions, and everything that has to stop it.
func TestSignInEntriesChangedByTheService(t *testing.T) {
	baseURL, _ := testutils.SetupTestApp(t)
	api := testutils.NewPBClient(t, baseURL)
	person := newOIDCPerson(t, baseURL)
	wsID := activeWorkspaceOf(t, api, person.userID, person.token)
	phone := extractID(t, baseURL, util.Coll.Records, person.token, map[string]any{
		util.Fields.Record.Key: "phone", util.Fields.Record.Value: "089 1", util.Fields.Record.Label: "Phone",
		util.Fields.Record.Type: util.TypeText, util.Fields.Record.Format: util.FormatDefault,
		util.Fields.Record.User: person.userID, util.Fields.Record.Workspace: wsID,
	})
	muffin := newOIDCService(t, baseURL, "https://muffin.example")
	const both = `{"userinfo":{"revoked_links":{"values":["phone","opening_hours"],"write":true}}}`

	// share approves and returns the consent data and the grant.
	share := func(claims string, decision map[string]any) (map[string]any, map[string]any) {
		t.Helper()
		decision["approve"] = true
		consent, location := person.approve(t, muffin.params(map[string]string{"claims": claims}), decision)
		resp, tokens := muffin.redeem(redirectParams(t, location).Get("code"))
		if resp.StatusCode != http.StatusOK {
			t.Fatalf("token: %d %v", resp.StatusCode, tokens)
		}
		_, info := userinfo(t, baseURL, tokens["access_token"].(string))
		return consent, info[util.OIDCClaimLinks].(map[string]any)["grants"].([]any)[0].(map[string]any)
	}
	write := func(grant map[string]any, etag string, values map[string]string) (int, map[string]any) {
		t.Helper()
		return person.post(t, "/api/grants/write", map[string]any{
			"id": grant["id"], "token": grant["token"], "etag": etag, "values": values,
		})
	}

	consent, grant := share(both, map[string]any{
		"links":  map[string]string{"phone": phone, "opening_hours": services.NewSignInEntry},
		"labels": map[string]string{"opening_hours": "Öffnungszeiten"},
	})
	if consent["write"].(map[string]any)["allowed"] != false {
		t.Fatalf("write = %v", consent["write"])
	}
	if got := grant["write"].([]any); len(got) != 1 || got[0] != "opening_hours" {
		t.Fatalf("only the entry left to the service may be written: %v", got)
	}

	status, out := write(grant, "", map[string]string{"opening_hours": "Mo 09:00-18:00"})
	if status != http.StatusOK || out["values"].(map[string]any)["opening_hours"] != "Mo 09:00-18:00" {
		t.Fatalf("write: %d %v", status, out)
	}
	if status, out := write(grant, "", map[string]string{"opening_hours": "x", "phone": "089 2"}); status != http.StatusForbidden || out["code"] == nil {
		t.Fatalf("an entry that may only be read: %d %v", status, out)
	}
	if status, _ := write(grant, `"old"`, map[string]string{"opening_hours": "x"}); status != http.StatusPreconditionFailed {
		t.Fatalf("a change made meanwhile was overwritten: %d", status)
	}
	if status, out := write(map[string]any{"id": grant["id"], "token": "wrong"}, "", map[string]string{"opening_hours": "x"}); out["status"] != services.GrantStatusNotFound {
		t.Fatalf("wrong token: %d %v", status, out)
	}

	// Coming back, the page knows the entry made last time. Both may be changed
	// now, and the token from before is spent.
	status, open := person.open(t, muffin.params(map[string]string{"claims": both}))
	if status != http.StatusOK || open["write"].(map[string]any)["allowed"] != true {
		t.Fatalf("open: %d %v", status, open["write"])
	}
	hours := ""
	for _, l := range open["links"].([]any) {
		if l := l.(map[string]any); l["key"] == "opening_hours" {
			for _, o := range l["options"].([]any) {
				if o := o.(map[string]any); o["shared"] == true {
					hours = o["id"].(string)
					if o["label"] != "Öffnungszeiten" || o["madeFor"] != true {
						t.Fatalf("the entry made for the service: %v", o)
					}
				}
			}
		}
	}
	old := grant
	_, grant = share(both, map[string]any{
		"links": map[string]string{"phone": phone, "opening_hours": hours}, "write": true,
	})
	if _, out := write(old, "", map[string]string{"phone": "x"}); out["status"] != services.GrantStatusNotFound {
		t.Fatalf("the spent token: %v", out)
	}
	if status, _ := write(grant, "", map[string]string{"phone": "089 2"}); status != http.StatusOK {
		t.Fatalf("write after allowing it: %d", status)
	}
	api.Get(util.Coll.Records, phone, person.token).Expect().Status(http.StatusOK).
		JSON().Object().Value(util.Fields.Record.Value).String().IsEqual("089 2")

	// The owner can't widen it past the consent screen, and ends it any time.
	api.Update(util.Coll.Links, grant["id"].(string), person.token, map[string]any{
		util.Fields.Link.WriteKeys: []string{"iban"},
	}).Expect().Status(http.StatusBadRequest)
	api.Update(util.Coll.Links, grant["id"].(string), person.token, map[string]any{
		util.Fields.Link.Status: util.StatusRevoked,
	}).Expect().Status(http.StatusOK)
	if _, out := write(grant, "", map[string]string{"phone": "089 3"}); out["status"] != util.StatusRevoked || out["values"] != nil {
		t.Fatalf("write after revoking: %v", out)
	}
	api.Get(util.Coll.Records, phone, person.token).Expect().Status(http.StatusOK).
		JSON().Object().Value(util.Fields.Record.Value).String().IsEqual("089 2")

	// A service that never asked to write can't, whatever the page sends.
	_, grant = share(`{"userinfo":{"revoked_links":{"values":["phone"]}}}`, map[string]any{
		"links": map[string]string{"phone": phone}, "write": true,
	})
	if status, _ := write(grant, "", map[string]string{"phone": "x"}); status != http.StatusForbidden || grant["write"] != nil {
		t.Fatalf("a service that never asked: %d %v", status, grant)
	}
}
