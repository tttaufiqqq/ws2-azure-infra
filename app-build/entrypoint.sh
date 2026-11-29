#!/bin/sh
# Runs at container start for every role (php-fpm, queue worker, scheduler).
set -e

# Configuration comes from environment variables that only exist at runtime
# (database hosts, passwords, APP_KEY), so it cannot be cached at build time.
# A bad or missing setting fails here, loudly, instead of on the first request.
php artisan config:cache --no-interaction >/dev/null

exec "$@"
