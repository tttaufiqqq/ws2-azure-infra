# Docker images

<!-- docs-nav:start -->
**[← Previous: Architecture](architecture.md) | [Docs index](README.md) | [Next: Deploy, redeploy and destroy →](deploy.md)**
<!-- docs-nav:end -->

This article explains why the app's Docker image is built the way it is: what each part of `app-build/` does, what the app needed, and what testing the image found. It is a promoted version of an explainer written during the first build, corrected for what happened later.

## 1. What was built

One file, `app-build/Dockerfile`, produces two small images:

| Target | Contains | Used for |
|---|---|---|
| `app` | PHP 8.3 php-fpm, the app code, production dependencies, built assets | Web requests (php-fpm), the queue worker and the scheduler: same image, different command |
| `web` | nginx and the static files only (CSS, JS, images) | Serves static files, forwards PHP requests to `app` |

In Kubernetes they run as two containers in one pod and talk over `127.0.0.1:9000`.

The Dockerfile sits in this repo, not in the app repo, so the app repo is untouched. The app repo is passed in as the build context and the files in `app-build/` come in as a named context (`--build-context cfg=app-build`).

## 2. What the app needed (from reading the app repo)

| Fact found | Consequence in the image |
|---|---|
| Laravel 12, PHP 8.3 | `php:8.3-fpm-alpine` |
| Five DB connections: MySQL, MariaDB and PostgreSQL | Extensions `pdo_mysql` and `pdo_pgsql` |
| Livewire, `league/csv`, Laravel core | `intl`, `bcmath`, `mbstring` (already in the base), `opcache`, `pcntl` for queue workers |
| Vite + Tailwind build | A Node stage that builds the assets, then is thrown away |
| `public/hot` exists on the dev machine | Excluded; otherwise Laravel would load assets from a dev server that does not exist |
| `public/test-ip-detection.php` is a debug page | Excluded from the image |
| Some routes use closures | `route:cache` is not used (it would fail) |
| Four `env()` calls outside `config/` | `clear_env = no` in php-fpm so they still see the real environment |
| Images up to 5 MB each, several per request | `upload_max_filesize` 6M, `post_max_size` 32M, nginx `client_max_body_size` 32m |
| Stored procedures with 60 s PDO timeouts | `max_execution_time` 60, nginx `fastcgi_read_timeout` 70s |
| Health route `/up` | Use it for Kubernetes probes |

## 3. Why each choice

**Alpine base.** The Alpine PHP image is far smaller than the Debian one. The trade-off is the musl C library, which is rarely a problem for a Laravel app. If a library misbehaves, switching `PHP_IMAGE` to the Debian variant is a one-line change.

**Multi-stage build.** Composer, Node, build tools and dev dependencies exist only in earlier stages. The final image has none of them, so it is smaller and has less to attack.

**Dependencies are installed before the code is copied.** `composer.json` and `composer.lock` are copied first, so Docker reuses that layer on every build where the lock file did not change. Only changed code rebuilds quickly.

**`--no-dev` and `--classmap-authoritative`.** Test and tooling packages are left out. The autoloader is a fixed map of classes, so PHP does not search the disk for them.

**Only the needed extensions, installed without leaving the installer behind.** The installer is mounted for one `RUN` and never stored in a layer.

**Runs as `www-data`, not root.** If the app is compromised, the attacker is not root in the container. Kubernetes can also enforce non-root. The nginx image is `nginx-unprivileged`, listening on 8080 rather than 80.

**Two images, one process each.** A container should do one job. This matches the earlier infra design (nginx and php-fpm as separate containers) and lets each be restarted and scaled on its own. The `web` image has no PHP at all, and every `.php` file is stripped from its `public/` folder.

**Configuration is not baked into the image.** There is no `.env`, no password and no key in the image. Everything is injected at runtime as environment variables. The same image runs in dev and prod.

**`config:cache` runs at container start, not at build.** Config depends on runtime values (hosts, passwords). The entrypoint caches it on start, which is fast, and a bad setting fails immediately rather than on the first request. `event:cache` and `view:cache` do not depend on the environment, so they run at build.

**OPcache with `validate_timestamps=0`.** Files never change inside a running container, so PHP never checks them again. That is a large speed gain, and it is only safe because the image is immutable.

**A strict `.dockerignore`.** It keeps `.env`, `vendor`, `node_modules`, `tests`, docs, the dev server's `hot` file and caches out of the build context. That makes builds quicker and prevents secrets from leaking in.

**nginx only runs `index.php`.** Any other `.php` request returns 404, and dotfiles are denied. It also reads the real client IP from `X-Forwarded-For` for requests from private ranges, because the app only trusts `127.0.0.1` as a proxy.

## 4. What the image does not do (on purpose)

- **No migrations.** Running them is a one-off job per database, not something every container does on start. The app has custom commands for its five databases, and `migrate:fresh` must never be used on it.
- **No `storage:link`.** Photos go to private Blob Storage through the app's `images` disk, not to the local disk ([ADR 0005](adr/0005-photos-in-private-blob-storage-served-by-the-app.md)).
- **No MySQL certificate baked in.** The app has an optional setting for the CA file; see [ADR 0004](adr/0004-keep-mysql-tls-and-change-the-app.md).

## 5. Open points, and what became of them

These were written as open on 27/11/2026. Where a later build settled them, the result is stated.

| Open point | What became of it |
|---|---|
| **MySQL TLS.** The app's database config set no SSL option, and Azure MySQL Flexible Server requires TLS. | Settled: TLS stays required and the app gained an optional CA setting ([ADR 0004](adr/0004-keep-mysql-tls-and-change-the-app.md)). The app connects to MySQL over TLS in all three builds. |
| **Sessions and cache** defaulted to files, and the queue to the `database` driver. | With one replica that works. The manifests now ask for two replicas, so they switch both to the database. Written, **not yet run** ([Load and zero-downtime testing](loadtesting.md)). |
| **Not tested in a cluster yet.** | Settled: the images have run on AKS in all three builds, against the real databases. |

## 6. Build it

From WSL, in the infra repo root:

```bash
docker buildx build --load --target app --build-context cfg=app-build \
  -f app-build/Dockerfile -t shelter-app:dev "/mnt/c/Users/taufi/Documents/Dev/Animal-Shelter-Workshop"
docker buildx build --load --target web --build-context cfg=app-build \
  -f app-build/Dockerfile -t shelter-web:dev "/mnt/c/Users/taufi/Documents/Dev/Animal-Shelter-Workshop"
```

## 7. Sizes (measured 27/11/2026, local, uncompressed)

| Image | Size | Where it comes from |
|---|---|---|
| `shelter-app` | 291 MB | `php:8.3-fpm-alpine` base 133 MB, extensions +43 MB, app code and production `vendor/` +84 MB |
| `shelter-web` | 82.9 MB | nginx-unprivileged on Alpine plus static files |

A registry stores layers compressed, so the pushed size is smaller. The biggest remaining part is the app's own `vendor/` directory. One thing that could trim it: `fakerphp/faker` sits in `require`, not `require-dev`, so it ships in production. Moving it needs a change in the app repo, so it was left alone.

## 8. What testing the image found

Checked by building both images and running them side by side (`docker run --network container:...`):

- Runs as `www-data` (uid 82); the web image runs as `nginx` (uid 101).
- All extensions load: `pdo_mysql`, `pdo_pgsql`, `intl`, `bcmath`, `pcntl`, OPcache, `mbstring`.
- Not in the image: `.env`, `public/hot`, `public/test-ip-detection.php`, `tests`, `node_modules`, docs, Pest.
- The web image contains no `.php` file.
- Responses through nginx: `/up` 200, `/` 200, `/login` 200, `/build/manifest.json` 200, `/test-ip-detection.php` 404, `/nope.php` 404, `/.env` 403.
- `/` renders with no database reachable (graceful degradation), and the container logs only 200s.

**A bug the test caught.** The first nginx config used `try_files $uri $uri/ /index.php?...`. For `/`, nginx matched the directory and looked for an `index.php` in it. The web image has no `.php` files, so it answered 403 instead of passing the request to PHP. Removing `$uri/` fixed it. Lesson: when PHP and nginx are split into two containers, the usual single-container nginx recipe needs this adjustment.

Not tested here: the migrations, the Azure databases, the ingress and real client IPs behind a load balancer.

<!-- docs-nav:start -->
**[← Previous: Architecture](architecture.md) | [Docs index](README.md) | [Next: Deploy, redeploy and destroy →](deploy.md)**
<!-- docs-nav:end -->
