# SSL/TLS and the MySQL choice

## The question

What is SSL, and why does it matter for connecting the app to MySQL?

## What SSL/TLS is

SSL is the technology that encrypts a network connection. TLS is its modern version; people still say "SSL" for both. It is what puts the padlock in a browser, and databases use it too.

It gives three things:

1. **Encryption.** Data in transit is scrambled, so someone watching the network sees noise instead of passwords or records.
2. **Identity.** The server proves who it is with a certificate, issued by a certificate authority (CA) that the client trusts.
3. **Integrity.** Changes made to the data in transit are detected.

## Why it came up

Azure MySQL Flexible Server has `require_secure_transport` turned on by default and refuses unencrypted connections. The app's database config (`config/database.php`) sets no SSL option for its MySQL connections (`shelter`, `animals`, `reporting`), so Azure would reject them.

The other engines are not affected:

| Engine | Behaviour |
|---|---|
| PostgreSQL Flexible Server | Requires TLS, but the app does not force a mode, so the client negotiates TLS on its own. Works. |
| MariaDB on the VM | TLS is not configured on the server at all. Works unencrypted. |

## The options

| | What changes | Trade-off |
|---|---|---|
| **A. Set `require_secure_transport = OFF` on the MySQL server** | One Terraform setting | Quick, leaves the app untouched. Traffic to MySQL is unencrypted, but it stays inside the private VNet, and the server has no public endpoint. |
| **B. Make the app use SSL** | Add `PDO::MYSQL_ATTR_SSL_CA` to the three MySQL connections, and ship a CA bundle in the image | The correct production fix. Needs a change in the app repo, a rebuild and a re-push. |

## Which is acceptable when

- **A** is reasonable for a short-lived learning project on a private network. The only people who could see the traffic are those already inside the VNet.
- **B** is what a real system should do. "It is on a private network" should not be the only protection.

## Decision: option B

Chosen on 27/11/2026. The server keeps `require_secure_transport = ON` (no Terraform change), and the app now asks for TLS.

**What changed in the app repo** (`config/database.php`, uncommitted, 5 lines added and 3 removed): the `reporting`, `shelter` and `animals` connections read an optional CA path from `DB1_SSL_CA`, `DB2_SSL_CA` and `DB3_SSL_CA`:

```php
'options' => [
    PDO::ATTR_TIMEOUT => 5,
    PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
] + (env('DB1_SSL_CA') ? [PDO::MYSQL_ATTR_SSL_CA => env('DB1_SSL_CA')] : []),
```

- If the variable is unset, the connection is exactly as before, so local development without TLS still works.
- `booking` (the MariaDB VM, no TLS) and `users` (PostgreSQL) are deliberately left alone. A CA on a server that has no TLS would make the connection fail.
- Verified by loading the real Laravel config in the image with and without the variables: the three connections get the CA only when set, and the timeouts and error mode are unchanged.

**No extra certificate file is needed.** The image's system bundle (`/etc/ssl/certs/ca-certificates.crt`) already contains DigiCert Global Root G2 and the Microsoft RSA and ECC Root CAs 2017, which sign Azure's database certificates. Set these in the pod:

```
DB1_SSL_CA=/etc/ssl/certs/ca-certificates.crt
DB2_SSL_CA=/etc/ssl/certs/ca-certificates.crt
DB3_SSL_CA=/etc/ssl/certs/ca-certificates.crt
```

The images were rebuilt and pushed as `shelter-app:v2` and `shelter-web:v2`. The connection is verified against the hostname, so the app must use the server's real name (`mysql-ws2-dev-myw-gi5l.mysql.database.azure.com`), not an IP address.

**Still untested:** a real TLS connection to the Azure MySQL server. That is the first thing to check from a pod once the manifests exist.

## Related

- The MariaDB VM has no TLS. Adding it would mean generating a certificate and configuring the server.
- Traffic from users to the app is a separate matter: that is TLS at the ingress or load balancer, not between the app and the database.
