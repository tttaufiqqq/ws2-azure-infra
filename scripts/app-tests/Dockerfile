# Image for running the app's own test suite (Pest) against throwaway databases.
# Build context: a clean copy of the app's source (see run.sh), never the working
# folder itself, so no .env file can end up inside.
FROM php:8.3-cli

RUN apt-get update \
 && apt-get install -y --no-install-recommends git unzip libpq-dev libzip-dev libicu-dev libpng-dev libjpeg-dev libfreetype6-dev \
 && rm -rf /var/lib/apt/lists/*

ADD --chmod=0755 https://github.com/mlocati/docker-php-extension-installer/releases/latest/download/install-php-extensions /usr/local/bin/
RUN install-php-extensions pdo_mysql pdo_pgsql intl bcmath pcntl zip gd exif opcache sockets

COPY --from=composer:2 /usr/bin/composer /usr/bin/composer

WORKDIR /app
COPY composer.json composer.lock ./
# Development dependencies are needed: Pest is one of them.
RUN composer install --no-interaction --no-progress --no-scripts --prefer-dist

COPY . .
# Empty on purpose: no values, so no real connection can come from them. They only stop dotenv warning.
RUN touch .env .env.testing
RUN composer dump-autoload --no-interaction \
 && mkdir -p storage/framework/{cache,sessions,views} storage/logs bootstrap/cache \
 && chmod -R 777 storage bootstrap/cache

# CI=true keeps Pest from waiting for input.
ENV CI=true
