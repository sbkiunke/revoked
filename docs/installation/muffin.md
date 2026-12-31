# Muffin

[Muffin](https://muffin.kiunke.dev) shows the apps of kiunke.dev in one place and takes bug reports
and wishes. A server that sets the three variables below lets the people on it connect their account
there. It is off by default, and a server of your own has no use for it.

| Variable | Meaning |
|---|---|
| `MUFFIN_URL` | Where Muffin takes messages (https). |
| `MUFFIN_SECRET` | What messages are signed with, at least 32 characters. Muffin holds the same one. |
| `MUFFIN_APP_URL` | Where people open Muffin (https). |

With settings that cannot work the server starts, leaves the feature off and logs why.

## Connecting

1. `/muffin` signs in with the passkey, for a [web session](../guide/vault.md#browser).
2. **Connect to Muffin** gets a code from Muffin and opens Muffin with it.
3. The person confirms there. The code works once and for ten minutes.

`/muffin` also ends the connection. Closing the account ends it too.

## What is sent

`POST <MUFFIN_URL>` with JSON:

```json
{"v":1,"app":"revoked","action":"code","account":{"ref":"…","name":"robin@example.com","version":"v0.54.1"}}
```

| `action` | When | Answer |
|---|---|---|
| `code` | the person asks for one | `{"code","expires_at"}`, or 409 while Muffin takes no connections |
| `update` | a new address, a server start, a visit to `/muffin` | `{"connected":bool}` |
| `remove` | the person disconnects or closes the account | 200 |

`ref` is the account's id. Entries, shares and identities are never sent, and nothing at all about an
account that never asked for a code.

`X-Muffin-Signature: t=<unix seconds>,v1=<hex>` carries the HMAC-SHA256 with `MUFFIN_SECRET` over
`<t>.<body>`. Example, for the secret `secret`, the body `{"v":1}` and `t=1798700000`:

```
t=1798700000,v1=ab2fc9451cbca8250b1d65849a14b91c1bd8ca97fac47ebcb137a3226116fc0c
```
