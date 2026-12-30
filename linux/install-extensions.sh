#!/bin/sh
set -eu

# Check each candidate in isolation before installing files into PHP.
install_external_extension() {
    for url in "https://pecl.php.net/get/$module-stable" "$fallback"; do
        [ -n "$url" ] || break
        echo "Trying $module from $url"
        status=$(curl -sSL --retry 3 -w '%{http_code}' -o archive.tgz "$url")
        case "$status" in
            200) ;;
            404) echo "Missing archive: $url" >&2; continue ;;
            *) echo "Cannot download $url (HTTP $status)" >&2; exit 1 ;;
        esac

        directory=$(mktemp -d "$PWD/$module.XXXXXX")
        tar -xzf archive.tgz --strip-components=1 -C "$directory"
        if docker-php-ext-configure "$directory" &&
            make -C "$directory" -j"$(nproc)" &&
            php -n -d "extension=$directory/modules/$module.so" --ri "$module"; then
            strip --strip-all "$directory/modules/$module.so"
            make -C "$directory" install
            docker-php-ext-enable "$module"
            echo "Installed $module from $url"
            return
        fi
        echo "Incompatible $module build from $url" >&2
    done
    echo "No usable release or fallback for $module" >&2
    exit 1
}

cd /tmp/extensions
tr -d '\r' < php-extensions.packages > packages
docker-php-source extract
while read -r module fallback; do
    case "$module" in
        ''|'#'*) continue ;;
        *[!a-z0-9_]*) echo "Invalid PHP module: $module" >&2; exit 1 ;;
    esac
    if [ -f "/usr/src/php/ext/$module/config.m4" ]; then
        printf '%s\n' "$module" >> bundled
    else
        install_external_extension
    fi
done < packages
