package routes

import (
	"errors"
	"net/http"

	"revoked/cmd/revoked/services"
	"revoked/util"

	"github.com/pocketbase/dbx"
	validation "github.com/pocketbase/ozzo-validation/v4"
	"github.com/pocketbase/pocketbase/core"
)

// WebVaultRoute is what the web vault (GET /vault) reads the signed-in
// person's own entries through, and changes them one at a time:
//
//	GET  /api/web/vault              sections and entries of the active workspace
//	POST /api/web/vault/{id}/value   {approval} -> {value}, a hidden entry's value
//	POST /api/web/vault/{id}/file    {approval} -> the file of an entry
//	POST /api/web/vault/{id}/change  {approval, value} -> the entry with its new value
//
// A hidden entry comes without its value or file name. Either takes a passkey
// approval for that entry, so a session left open on a screen, or stolen, does
// not give them away. The approval is needed for a hidden file only. Every
// change takes one, so such a session alone changes nothing. An
// end-to-end encrypted entry is listed and never opened here.
func WebVaultRoute(app core.App) {
	app.OnServe().BindFunc(func(e *core.ServeEvent) error {
		e.Router.GET("/api/web/vault", func(re *core.RequestEvent) error {
			return listWebVault(app, re)
		})
		e.Router.POST("/api/web/vault/{id}/value", func(re *core.RequestEvent) error {
			_, source, ok := webVaultEntry(app, re)
			if !ok {
				return nil
			}
			f := util.Fields.Record
			if source.GetString(f.Type) == util.TypeFile {
				return appErrorResponse(re, http.StatusNotFound, &util.Errors.RecordNotFound)
			}
			re.Response.Header().Set("Cache-Control", "no-store")
			return re.JSON(http.StatusOK, map[string]any{"value": source.GetString(f.Value)})
		})
		e.Router.POST("/api/web/vault/{id}/file", func(re *core.RequestEvent) error {
			_, source, ok := webVaultEntry(app, re)
			if !ok {
				return nil
			}
			f := util.Fields.Record
			stored := source.GetString(f.File)
			if source.GetString(f.Type) != util.TypeFile || stored == "" {
				return appErrorResponse(re, http.StatusNotFound, &util.Errors.RecordNotFound)
			}
			fsys, err := app.NewFilesystem()
			if err != nil {
				return re.InternalServerError("Failed to open storage.", err)
			}
			defer fsys.Close()
			// An attachment, never sniffed, as on the public file route.
			h := re.Response.Header()
			h.Set("Content-Disposition", attachmentDisposition(services.FileDownloadName(source)))
			h.Set("X-Content-Type-Options", "nosniff")
			h.Set("Cache-Control", "no-store")
			if mime := source.GetString(f.Mime); mime != "" {
				h.Set("Content-Type", mime)
			}
			return fsys.Serve(re.Response, re.Request, source.BaseFilesPath()+"/"+stored, stored)
		})
		e.Router.POST("/api/web/vault/{id}/change", func(re *core.RequestEvent) error {
			return changeWebVaultEntry(app, re)
		})
		return e.Next()
	})
}

// changeWebVaultEntry gives one of the person's entries a new value. Its key,
// label, type and who reads it stay as they are.
func changeWebVaultEntry(app core.App, re *core.RequestEvent) error {
	rec, source, ok := findWebVaultEntry(app, re)
	if !ok {
		return nil
	}
	f := util.Fields.Record
	if source.GetString(f.Type) == util.TypeFile {
		return appErrorResponse(re, http.StatusNotFound, &util.Errors.RecordNotFound)
	}
	var body struct {
		Approval string `json:"approval"`
		Value    string `json:"value"`
	}
	if err := re.BindBody(&body); err != nil {
		return appErrorResponse(re, http.StatusBadRequest, &util.Errors.InvalidRequestBody)
	}
	if !takeApproval(body.Approval, re.Auth.Id, ApprovalPurposeChange, rec.Id) {
		return appErrorResponse(re, http.StatusForbidden, &util.Errors.ApprovalInvalid)
	}
	old := source.PublicExport()
	source.Set(f.Value, body.Value)
	if err := app.Save(source); err != nil {
		var verr validation.Errors
		if errors.As(err, &verr) {
			return re.BadRequestError("The entry could not be saved.", verr)
		}
		return re.InternalServerError("Failed to save the entry", err)
	}
	services.RecordAudit(app, services.AuditEntry{
		Action:     util.AuditActionUpdate,
		Collection: util.Coll.Records,
		RecordId:   source.Id,
		Workspace:  source.GetString(f.Workspace),
		User:       re.Auth.Id,
		Ip:         re.Request.RemoteAddr,
		UserAgent:  re.Request.UserAgent(),
		OldData:    old,
		NewData:    source.PublicExport(),
	})
	if rec.Id == source.Id {
		rec = source
	}
	re.Response.Header().Set("Cache-Control", "no-store")
	return re.JSON(http.StatusOK, webVaultView(rec, source))
}

// webVaultPerson is the signed-in person, within the read limit, or the
// refusal is written.
func webVaultPerson(re *core.RequestEvent) bool {
	if re.Auth == nil || re.Auth.Collection().Name != util.Coll.Users {
		return denyGate(re, http.StatusUnauthorized, &util.Errors.NotAuthenticated)
	}
	if !allowRequest(re, vaultReadLimiter, "web|"+re.Auth.Id) {
		_ = rateLimitedResponse(re)
		return false
	}
	return true
}

func listWebVault(app core.App, re *core.RequestEvent) error {
	if !webVaultPerson(re) {
		return nil
	}
	re.Response.Header().Set("Cache-Control", "no-store")
	workspaceID := re.Auth.GetString(util.Fields.User.ActiveWorkspace)
	name := ""
	sections, records := []map[string]any{}, []map[string]any{}
	// An account made on the page has no workspace yet, and so no entries.
	if workspaceID != "" {
		if _, member := util.WorkspaceMemberOf(app, workspaceID, re.Auth.Id); !member {
			return appErrorResponse(re, http.StatusForbidden, &util.Errors.NotWorkspaceMember)
		}
		if workspace, err := app.FindRecordById(util.Coll.Workspaces, workspaceID); err == nil {
			name = workspace.GetString(util.Fields.Workspace.Name)
		}
		// The person's own rows only. What others shared with them is not
		// theirs, and the app shows it apart as well.
		own := dbx.HashExp{util.Fields.Record.User: re.Auth.Id, util.Fields.Record.Workspace: workspaceID}
		rows, err := app.FindAllRecords(util.Coll.Records, own)
		if err != nil {
			return re.InternalServerError("Failed to list the vault", err)
		}
		byID := make(map[string]*core.Record, len(rows))
		for _, rec := range rows {
			byID[rec.Id] = rec
		}
		for _, rec := range rows {
			source := rec
			if parent := rec.GetString(util.Fields.Record.AliasOf); parent != "" {
				source = byID[parent]
			}
			records = append(records, webVaultView(rec, source))
		}
		groups, err := app.FindAllRecords(util.Coll.Sections, own)
		if err != nil {
			return re.InternalServerError("Failed to list the sections", err)
		}
		for _, section := range groups {
			held := []string{}
			for _, id := range section.GetStringSlice(util.Fields.Section.Records) {
				if byID[id] != nil {
					held = append(held, id)
				}
			}
			sections = append(sections, map[string]any{
				"id":      section.Id,
				"name":    section.GetString(util.Fields.Section.Name),
				"records": held,
			})
		}
	}
	return re.JSON(http.StatusOK, map[string]any{
		"workspace": name,
		"sections":  sections,
		"records":   records,
	})
}

// webVaultHidden reports whether an entry is hidden. An alias of a hidden
// entry is hidden too, whatever it says itself: it shows the same value.
func webVaultHidden(rec, source *core.Record) bool {
	f := util.Fields.Record
	return rec.GetString(f.Format) == util.FormatHidden || source.GetString(f.Format) == util.FormatHidden
}

// webVaultView is an entry as the list shows it. source is what an alias reads
// from, rec itself otherwise, and nil when it is gone.
func webVaultView(rec, source *core.Record) map[string]any {
	f := util.Fields.Record
	view := map[string]any{
		"id":      rec.Id,
		"key":     rec.GetString(f.Key),
		"label":   rec.GetString(f.Label),
		"type":    rec.GetString(f.Type),
		"state":   "open",
		"alias":   rec.GetString(f.AliasOf) != "",
		"hasFile": false,
	}
	if source == nil {
		view["state"] = "gone"
		return view
	}
	view["type"] = source.GetString(f.Type)
	view["hasFile"] = source.GetString(f.Type) == util.TypeFile && source.GetString(f.File) != ""
	switch {
	case services.IsSealed(rec) || services.IsSealed(source):
		view["state"] = "encrypted"
	case webVaultHidden(rec, source):
		view["state"] = "hidden"
	case source.GetString(f.Type) == util.TypeFile:
		view["filename"] = services.FileDownloadName(source)
		view["size"] = source.GetInt(f.Size)
	default:
		view["value"] = source.GetString(f.Value)
	}
	return view
}

// webVaultEntry is findWebVaultEntry for reading: a hidden entry takes the
// approval in the body.
func webVaultEntry(app core.App, re *core.RequestEvent) (rec, source *core.Record, ok bool) {
	rec, source, ok = findWebVaultEntry(app, re)
	if !ok || !webVaultHidden(rec, source) {
		return rec, source, ok
	}
	var body struct {
		Approval string `json:"approval"`
	}
	_ = re.BindBody(&body)
	if !takeApproval(body.Approval, re.Auth.Id, ApprovalPurposeReveal, rec.Id) {
		return nil, nil, denyGate(re, http.StatusForbidden, &util.Errors.ApprovalInvalid)
	}
	return rec, source, true
}

// findWebVaultEntry finds one of the person's own entries, with what it reads
// from, or writes the refusal. Someone else's entry looks exactly like a
// missing one.
func findWebVaultEntry(app core.App, re *core.RequestEvent) (rec, source *core.Record, ok bool) {
	if !webVaultPerson(re) {
		return nil, nil, false
	}
	missing := func() (*core.Record, *core.Record, bool) {
		return nil, nil, denyGate(re, http.StatusNotFound, &util.Errors.RecordNotFound)
	}
	f := util.Fields.Record
	workspaceID := re.Auth.GetString(util.Fields.User.ActiveWorkspace)
	mine := func(r *core.Record) bool {
		return r != nil && r.GetString(f.User) == re.Auth.Id && r.GetString(f.Workspace) == workspaceID
	}
	rec, err := app.FindRecordById(util.Coll.Records, re.Request.PathValue("id"))
	if err != nil || !mine(rec) {
		return missing()
	}
	if _, member := util.WorkspaceMemberOf(app, workspaceID, re.Auth.Id); !member {
		return missing()
	}
	source, found := sourceRecord(app, rec)
	if !found || !mine(source) {
		return missing()
	}
	if services.IsSealed(rec) || services.IsSealed(source) {
		return nil, nil, denyGate(re, http.StatusBadRequest, &util.Errors.SealedRecordUnsupported)
	}
	return rec, source, true
}
