# syntax=docker/dockerfile:1.7
#
# Animal Shelter (Laravel 12 / PHP 8.3) -> two small images from one file:
#   --target app   php-fpm (also runs the queue worker and the scheduler)
#   --target web   nginx, serving static files and forwarding PHP to the app
#
# Build context = the app repository. The files next to this Dockerfile are
# passed as a named context, so the app repo is never modified:
#
#   docker buildx build --target app --build-context cfg=app-build \
#       -f app-build/Dockerfile -t shelter-app:dev <path to app repo>
#
# Why each choice is made: docs/explainers/07-the-docker-image.md

ARG PHP_IMAGE=php:8.3-fpm-alpine
ARG NODE_IMAGE=node:22-alpine
ARG NGINX_IMAGE=nginxinc/nginx-unprivileged:1.28-alpine

###############################################################################
# php-base: PHP + only the extensions this app needs. Shared by build and run.
###############################################################################
FROM ${PHP_IMAGE} AS php-base

# The extension installer is mounted for this one RUN, so it never lands in a layer.
# pdo_mysql  -> MySQL and MariaDB connections     pdo_pgsql -> PostgreSQL connection
# intl, bcmath, pcntl, opcache -> required by Laravel/Livewire/queue workers/performance
RUN --mount=type=bind,from=mlocati/php-extension-installer:2,source=/usr/bin/install-php-extensions,target=/usr/local/bin/install-php-extensions \
    install-php-extensions pdo_mysql pdo_pgsql intl bcmath pcntl opcache

###############################################################################
# vendor: production PHP dependencies and the optimised autoloader.
###############################################################################
FROM php-base AS vendor
COPY --from=composer:2 /usr/bin/composer /usr/local/bin/composer
ENV COMPOSER_ALLOW_SUPERUSER=1 \
    COMPOSER_NO_INTERACTION=1
WORKDIR /app

# Dependencies first: this layer is reused until composer.lock changes.
COPY composer.json composer.lock ./
RUN --mount=type=cache,target=/root/.composer/cache \
    composer install --no-dev --no-scripts --no-autoloader --prefer-dist

COPY . .

# The skeleton of writable directories (the build context excludes their contents).
RUN mkdir -p storage/framework/cache/data storage/framework/sessions storage/framework/views storage/logs bootstrap/cache \
 && composer dump-autoload --no-dev --classmap-authoritative \
 && php artisan package:discover --ansi \
 && php artisan event:cache \
 && php artisan view:cache

# Static files only, for the web image: public/ without any .php file.
RUN mkdir /static && cp -r public/. /static/ && find /static -name '*.php' -delete

###############################################################################
# assets: Vite/Tailwind build. Node never reaches the final images.
###############################################################################
FROM ${NODE_IMAGE} AS assets
WORKDIR /app
COPY package.json package-lock.json ./
RUN --mount=type=cache,target=/root/.npm \
    npm ci --no-audit --no-fund
COPY vite.config.js tailwind.config.js postcss.config.js ./
COPY resources ./resources
# Tailwind scans the framework's pagination views for class names.
COPY --from=vendor /app/vendor/laravel/framework/src/Illuminate/Pagination/resources ./vendor/laravel/framework/src/Illuminate/Pagination/resources
RUN npm run build

###############################################################################
# app: php-fpm. Runs as www-data, never as root.
###############################################################################
FROM php-base AS app
WORKDIR /var/www/html

COPY --from=cfg php.ini        /usr/local/etc/php/conf.d/zz-app.ini
COPY --from=cfg php-fpm.conf   /usr/local/etc/php-fpm.d/www.conf
COPY --from=cfg entrypoint.sh  /usr/local/bin/entrypoint

COPY --from=vendor --chown=www-data:www-data /app ./
COPY --from=assets --chown=www-data:www-data /app/public/build ./public/build

RUN chmod +x /usr/local/bin/entrypoint

LABEL org.opencontainers.image.title="shelter-app" \
      org.opencontainers.image.description="Animal Shelter Laravel app, php-fpm"

USER www-data
EXPOSE 9000
ENTRYPOINT ["entrypoint"]
CMD ["php-fpm"]

###############################################################################
# web: nginx (unprivileged, port 8080) in front of php-fpm in the same pod.
###############################################################################
FROM ${NGINX_IMAGE} AS web
COPY --from=cfg nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=vendor /static /var/www/html/public
COPY --from=assets /app/public/build /var/www/html/public/build

LABEL org.opencontainers.image.title="shelter-web" \
      org.opencontainers.image.description="nginx for the Animal Shelter app"

EXPOSE 8080
