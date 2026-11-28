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

FROM php:${PHP_VERSION}-zts-trixie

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
COPY linux/php-extensions.packages /tmp/extensions/bundled.packages
COPY common/php-extensions.packages /tmp/extensions/downloaded.packages
RUN tr -d '\r' < /tmp/extensions/bundled.packages > /tmp/php-extensions.packages \
 && tr -d '\r' < /tmp/extensions/downloaded.packages >> /tmp/php-extensions.packages \
 && xargs install-php-extensions < /tmp/php-extensions.packages \
 && rm -rf /tmp/extensions /tmp/php-extensions.packages

COPY linux/imagemagick-policy.xml /etc/ImageMagick-7/policy.xml

# Farah
COPY --from=build --chmod=755 /solution/common/Farah/bin/Release/net9.0/linux-*/publish/farah /farah/bin/farah
COPY --chmod=777 linux/farah/index.php /farah/index.php
# The bundled front controller uses /farah as its working directory.
RUN install -d -o www-data -g www-data /farah/.cache /farah/.data
RUN git config --global --add safe.directory '*'
ENV FARAH_AUTOLOAD_FILE="/var/www/vendor/autoload.php" \
    PATH="/farah/bin:${PATH}"
HEALTHCHECK CMD ["farah", "health"]
ENTRYPOINT []
CMD ["farah", "serve"]

# Composer
ENV COMPOSER_ALLOW_SUPERUSER=1
ADD --chmod=755 https://getcomposer.org/download/latest-2.x/composer.phar /usr/local/bin/composer

# Default application
RUN composer require slothsoft/farah --no-interaction --prefer-dist --optimize-autoloader \
 && composer config license proprietary \
 && install -d -o www-data -g www-data /var/www/html \
 && rm -f /var/www/html/index.html \
 && test -f /var/www/vendor/autoload.php \
 && php -r 'exit(PHP_ZTS ? 0 : 1);' \
 && composer --version \
 && firefox --version \
 && git --version \
 && 7z --help > /dev/null \
 && unzip -v > /dev/null \
 && chown -R www-data:www-data /var/www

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
 && php --ri parallel \
 && php --ri imagick \
 && php -m > /tmp/php-modules \
 && grep -Fx 'Zend OPcache' /tmp/php-modules \
 && openssl version > /tmp/openssl-version \
 && grep -E '^OpenSSL 3\.' /tmp/openssl-version \
 && curl --version > /tmp/curl-version \
 && grep -E 'OpenSSL/3\.' /tmp/curl-version \
 && rm -f /tmp/php-modules /tmp/openssl-version /tmp/curl-version
