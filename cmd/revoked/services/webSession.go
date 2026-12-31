package services

import (
	"errors"
	"strings"

	"revoked/util"

	"github.com/golang-jwt/jwt/v5"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/security"
)

// webSessionTokenType is a token type PocketBase does not know. Everything
// that has not been taught about web sessions therefore refuses one, instead
// of taking it for the app's session.
const webSessionTokenType = "revokedWeb"

// webSessionKey signs web sessions. The account's token key is part of it, so
// whatever ends the account's sessions ends these too; the prefix keeps the
// key apart from the one PocketBase signs its own tokens with.
func webSessionKey(user *core.Record) (string, error) {
	secret := user.Collection().AuthToken.Secret
	if user.TokenKey() == "" || secret == "" {
		return "", core.ErrMissingSigningKey
	}
	return webSessionTokenType + "\x00" + user.TokenKey() + "\x00" + secret, nil
}

// NewWebSessionToken signs user in to the web vault for util.WebSessionTTL. It
// cannot be renewed: afterwards the passkey is asked for again.
func NewWebSessionToken(user *core.Record) (string, error) {
	key, err := webSessionKey(user)
	if err != nil {
		return "", err
	}
	return security.NewJWT(jwt.MapClaims{
		core.TokenClaimType:         webSessionTokenType,
		core.TokenClaimId:           user.Id,
		core.TokenClaimCollectionId: user.Collection().Id,
	}, key, util.WebSessionTTL)
}

// IsWebSessionToken reports whether token claims to be a web session. It
// verifies nothing.
func IsWebSessionToken(token string) bool {
	claims, err := security.ParseUnverifiedJWT(token)
	return err == nil && claims[core.TokenClaimType] == webSessionTokenType
}

// FindWebSessionUser returns the account a web session belongs to, once its
// signature and expiry are checked.
func FindWebSessionUser(app core.App, token string) (*core.Record, error) {
	if !IsWebSessionToken(token) {
		return nil, errors.New("not a web session")
	}
	claims, err := security.ParseUnverifiedJWT(token)
	if err != nil {
		return nil, err
	}
	id, _ := claims[core.TokenClaimId].(string)
	user, err := app.FindRecordById(util.Coll.Users, id)
	if err != nil {
		return nil, err
	}
	if claims[core.TokenClaimCollectionId] != user.Collection().Id {
		return nil, errors.New("web session of another collection")
	}
	key, err := webSessionKey(user)
	if err != nil {
		return nil, err
	}
	if _, err := security.ParseJWT(token, key); err != nil {
		return nil, err
	}
	return user, nil
}

// BearerToken is the token of an Authorization header, read the way
// PocketBase reads it: the scheme is optional.
func BearerToken(header string) string {
	if len(header) > 7 && strings.EqualFold(header[:7], "Bearer ") {
		return header[7:]
	}
	return header
}
