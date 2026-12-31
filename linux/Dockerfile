ARG PHP_VERSION=8.2

FROM --platform=$BUILDPLATFORM mcr.microsoft.com/dotnet/sdk:9.0-bookworm-slim AS build

ARG TARGETARCH

WORKDIR /solution

COPY . .

RUN case "$TARGETARCH" in \
        amd64) runtimeArchitecture=x64 ;; \
        arm64) runtimeArchitecture=arm64 ;; \
        *) echo "Unsupported Linux architecture: $TARGETARCH" >&2; exit 1 ;; \
    esac \
 && dotnet publish --runtime "linux-${runtimeArchitecture}"

FROM php:${PHP_VERSION}-zts-trixie AS runtime

ARG TARGETARCH
ARG DEBIAN_FRONTEND=noninteractive
ENV MOZ_DISABLE_CONTENT_SANDBOX=1
WORKDIR /var/www

COPY linux/farah-common.packages /tmp/farah-common.packages

RUN apt-get update \
 && xargs apt-get install -y --no-install-recommends < /tmp/farah-common.packages \
 && rm -f /tmp/farah-common.packages \
 && apt-get clean \
 && rm -rf /var/lib/apt/lists/*

ADD --chmod=755 https://github.com/mlocati/docker-php-extension-installer/releases/latest/download/install-php-extensions /usr/local/bin/install-php-extensions
COPY linux/install-extensions.sh linux/php-extensions.packages /tmp/extensions/
# Purge the Imagick headers before install-php-extensions marks existing
# packages as manually installed.
# hadolint ignore=DL3008
RUN apt-get update \
 && apt-get install -y --no-install-recommends libmagickwand-dev \
 && sh /tmp/extensions/install-extensions.sh \
 && apt-get purge -y --auto-remove libmagickwand-dev \
 && xargs install-php-extensions < /tmp/extensions/bundled \
 && apt-get clean \
 && rm -rf /var/lib/apt/lists/* /tmp/extensions

COPY linux/imagemagick-policy.xml /etc/ImageMagick-7/policy.xml

# Farah
COPY --from=build --chmod=755 /solution/common/Farah/bin/Release/net9.0/linux-*/publish/farah /farah/bin/farah
COPY --chmod=777 common/index.php /farah/index.php
RUN git config --global --add safe.directory '*'
ENV FARAH_APP_ROOT="/var/www" \
    FARAH_AUTOLOAD_FILE="vendor/autoload.php" \
    FARAH_TRUST_X_FORWARDED_PROTO=1 \
    PATH="/farah/bin:${PATH}"
ENTRYPOINT []
CMD ["farah", "serve"]

# Composer
ENV COMPOSER_ALLOW_SUPERUSER=1
ADD --chmod=755 https://getcomposer.org/download/latest-2.x/composer.phar /usr/local/bin/composer

# Runtime checks
RUN install -d -o www-data -g www-data /var/www/html \
 && rm -f /var/www/html/index.html \
 && php -r 'exit(PHP_ZTS ? 0 : 1);' \
 && composer --version \
 && firefox --version \
 && git --version \
 && 7z --help > /dev/null \
 && unzip -v > /dev/null

# Apache
ENV SERVER_NAME=localhost
EXPOSE 80
COPY linux/php.ini /usr/local/etc/php/conf.d/99-farah.ini
COPY linux/apache.conf /etc/apache2/conf-available/custom.conf
COPY --chmod=755 linux/apache2-foreground /usr/local/bin/apache2-foreground
RUN a2enmod fcgid \
 && a2enconf custom \
 && apache2ctl -t \
 && php -v \
 && php -m \
 && php --ri ds \
 && php --ri parallel \
 && php --ri imagick \
 && php -m > /tmp/php-modules \
 && grep -Fx 'Zend OPcache' /tmp/php-modules \
 && openssl version > /tmp/openssl-version \
 && grep -E '^OpenSSL 3\.' /tmp/openssl-version \
 && curl --version > /tmp/curl-version \
 && grep -E 'OpenSSL/3\.' /tmp/curl-version \
 && rm -f /tmp/php-modules /tmp/openssl-version /tmp/curl-version

FROM runtime AS application

RUN composer require slothsoft/farah --no-interaction --prefer-dist --optimize-autoloader \
 && composer config license proprietary \
 && test -f /var/www/vendor/autoload.php \
 && chown -R www-data:www-data /var/www
HEALTHCHECK CMD ["farah", "health"]
