# Farah CMS server for Linux and Windows containers

[![Docker](https://github.com/Faulo/docker-farah/actions/workflows/docker.yml/badge.svg?branch=main)](https://github.com/Faulo/docker-farah/actions/workflows/docker.yml) [![Docker image updated](https://img.shields.io/docker/last-updated/faulo/farah/latest)](https://hub.docker.com/r/faulo/farah/tags?name=latest) [![License: MIT](https://img.shields.io/github/license/Faulo/docker-farah)](LICENSE) [![Platforms: Linux amd64 and arm64, Windows amd64](https://img.shields.io/badge/platforms-Linux%20amd64%20%7C%20arm64%20%7C%20Windows%20amd64-0078D4)](#available-images)

[`faulo/farah`](https://hub.docker.com/r/faulo/farah) runs Farah CMS applications
with Apache, PHP, and Composer on Linux and Windows. Choose a PHP release,
mount your application, and let the included launcher install its Composer
dependencies before starting the web server.

The image includes a minimal Farah application, a built-in HTTP health check,
and tools for image processing, browser automation, and archive handling.

[Docker Hub](https://hub.docker.com/r/faulo/farah) ·
[Image tags](https://hub.docker.com/r/faulo/farah/tags) ·
[Report an issue](https://github.com/Faulo/docker-farah/issues)

## Available images

Active PHP variants are `8.2`, `8.3`, `8.4`, `8.5`, and `8.6`, all built with
Zend Thread Safety (ZTS). The `latest` tag family aliases PHP `8.6`.

| Tag, shown for PHP 8.6 | Platform |
| --- | --- |
| `8.6`, `latest` | Linux amd64, Linux arm64, and Windows amd64 |
| `8.6-linux`, `latest-linux` | Linux amd64 and arm64 |
| `8.6-linux-amd64`, `latest-linux-amd64` | Linux amd64 |
| `8.6-linux-arm64`, `latest-linux-arm64` | Linux arm64 |
| `8.6-windows`, `latest-windows` | Windows amd64, Server Core LTSC 2019 |
| `8.6-windows-ltsc2019`, `latest-windows-ltsc2019` | Windows amd64, Server Core LTSC 2019 |

The same versioned tag structure applies to every PHP variant. Use `latest`
for automatic platform selection, a PHP tag to select a release line, or a
platform-specific tag when your deployment needs one. Use an image digest
when a deployment needs a fixed image revision.

Linux variants use the official PHP ZTS images on Debian Trixie Slim.
Both platforms run PHP through Apache FastCGI. Windows variants use
`faulo/choco:windowsservercore-ltsc2019` and require a compatible Windows
container engine and isolation mode.

Previously published PHP 7.4 through 8.1 tags remain available, but are no
longer rebuilt or tested. Those frozen images retain their previous runtime
and extensions. These PHP branches no longer receive upstream security updates; consult
[PHP's supported versions](https://www.php.net/supported-versions.php) when
choosing a release.

### Historical PHP2Shell security status

Verified on **2026-10-24** against the images published by
[this build](https://github.com/Faulo/docker-farah/actions/runs/40089886123).
This matrix covers **CVE-2026-109618** and **CVE-2026-109619**, collectively
known as PHP2Shell; see the [PHP security advisory](https://www.php.net/archive/2026.php#2026-10-21-5).
`Included` and `Backport` mean both fixes are present; `Missing` means they
are absent.

| PHP branch | Linux amd64 | Linux arm64 | Windows amd64 (LTSC 2019) |
| --- | --- | --- | --- |
| 7.4 | Backport (`7.4.33-31`) | Backport (`7.4.33-31`) | Missing (`7.4.33`) |
| 8.0 | Backport (`8.0.30-25`) | Backport (`8.0.30-25`) | Missing (`8.0.30`) |
| 8.1 | Backport (`8.1.34-9`) | Missing (`8.1.34-8`) | Missing (`8.1.34`) |
| 8.2 | Included (`8.2.35`) | Missing (`8.2.34`) | Included (`8.2.35`) |
| 8.3 | Included (`8.3.36`) | Missing (`8.3.35`) | Included (`8.3.36`) |
| 8.4 | Included (`8.4.27`) | Included (`8.4.27`) | Included (`8.4.27`) |
| 8.5 | Included (`8.5.12`) | Missing (`8.5.11`) | Included (`8.5.12`) |

Legacy Linux versions above include the Debian package revision; package
epochs and distribution build suffixes are omitted. Sury supplies the
backports, so `php --version` alone cannot identify whether a legacy image
contains these fixes. Linux status was checked against both CLI and Apache
module packages; Windows status was checked against the installed PHP build.

The [upstream legacy backports](https://www.php.net/archive/2026.php#2026-10-21-5)
disable session upload progress and terminate the PHP worker on memory
exhaustion. PHP 7.4 through 8.1 remain end-of-life versions.

## Quick start

Start the bundled application:

```console
docker run --detach --name farah --publish 8080:80 faulo/farah:latest
```

Open [http://localhost:8080/slothsoft@farah/phpinfo](http://localhost:8080/slothsoft@farah/phpinfo)
to view the PHP information page. The bundled application provides this
endpoint without an application mount; a site homepage requires your own
application and sitemap.

Inspect startup output and run the health probe:

```console
docker logs --follow farah
docker exec farah farah health
```

The container listens on HTTP port 80. Its default command is
`farah serve`. Supplying another command replaces server startup completely:

```console
docker run --rm faulo/farah:latest php --version
docker run --rm faulo/farah:latest composer --version
```

## Run your application

Your application directory should contain its `composer.json`, optional
`composer.lock`, and public files under `html/`. Require `slothsoft/farah`
and register your sitemap from your application's Composer bootstrap, typically
with `Kernel::setCurrentSitemap()`. The image does not supply a site sitemap.

For a Linux container engine, save this as `compose.yaml` and place your
application in `./app`:

```yaml
services:
  farah:
    image: faulo/farah:latest-linux
    ports:
      - "8080:80"
    environment:
      SERVER_NAME: localhost
      COMPOSER_UPDATE: install
    volumes:
      - type: bind
        source: ./app
        target: /var/www
```

For a Windows container engine, use this configuration instead:

```yaml
services:
  farah:
    image: faulo/farah:latest-windows
    ports:
      - "8080:80"
    environment:
      SERVER_NAME: localhost
      COMPOSER_UPDATE: install
    volumes:
      - type: bind
        source: ./app
        target: c:/www
```

Start the server:

```console
docker compose up -d
docker compose logs --follow farah
```

The application mount replaces the bundled application. Startup runs Composer
in the application root, so the mount must allow dependency installation unless
you supply an existing `vendor/` directory and set `COMPOSER_UPDATE=skip`.
On Linux, Apache serves requests as `www-data`; give that user read access to
application files and write access to any application-managed data directories.

The [test application](test-files/application) demonstrates Composer bootstrap
and sitemap registration.

### Application paths

| Purpose | Linux | Windows |
| --- | --- | --- |
| Application root and Composer working directory | `/var/www` | `C:/www` |
| Public document root | `/var/www/html` | `C:/www/html` |
| Default HTTP working directory (`FARAH_APP_ROOT`) | `/var/www` | `C:/www` |
| Default Composer autoloader (`FARAH_AUTOLOAD_FILE`) | `vendor/autoload.php` | `vendor/autoload.php` |

Before loading Composer and application bootstrap code, the Farah front
controller changes to `FARAH_APP_ROOT`. Relative file paths in bootstrap and
HTTP requests therefore resolve from the application root. If the configured
directory cannot be entered, the controller returns HTTP 500 and reports the
configuration error before loading the autoloader. An unset or empty
`FARAH_APP_ROOT` preserves PHP's existing working directory.

Override `FARAH_APP_ROOT` for a different application layout. For example, a
DDEV setup reusing the front controller sets `FARAH_APP_ROOT=/var/www/html`.
Relative `FARAH_AUTOLOAD_FILE` values resolve from that root; absolute
autoloader overrides remain supported. This setting controls HTTP requests;
the launcher's Composer working directory remains the platform application
root listed above.

Cache and data locations are application configuration. The Dockerfiles do
not create `.cache` or `.data` directories beside the front controller;
configure the required locations and permissions in your application.

Both images use the shared [Farah front controller](common/index.php).
The public document root starts empty, allowing it to be used as a Windows
bind-mount destination. Your application can supply its own index page.

Apache routes requests without a matching public resource through the bundled
Farah front controller. The `/slothsoft@farah/phpinfo` route also provides
the endpoint used by the image's health check.

## Configuration

| Variable | Default | Purpose |
| --- | --- | --- |
| `SERVER_NAME` | `localhost` | Apache server name |
| `COMPOSER_UPDATE` | `install` | Composer startup mode, listed below |
| `FARAH_APP_ROOT` | `/var/www` on Linux, `C:/www` on Windows | HTTP working directory, entered before Composer bootstrap |
| `FARAH_AUTOLOAD_FILE` | `vendor/autoload.php` | Autoloader path relative to `FARAH_APP_ROOT`, or an absolute path |
| `FARAH_PAGE_TYPE` | Unset | Default stream for sitemap pages without an explicit stream, on PHP 8.2 and newer |
| `FARAH_TRUST_X_FORWARDED_PROTO` | `1` | Set to `0` to ignore `X-Forwarded-Proto`. Unset also means enabled. |
| `MOZ_DISABLE_CONTENT_SANDBOX` | `1` | Disable Firefox's content-process sandbox for browser automation |

Set `FARAH_PAGE_TYPE=xml` for `application/xhtml+xml`, or
`FARAH_PAGE_TYPE=html` for `text/html`. Asset URLs do not inherit this
setting.

### Reverse proxies

When a proxy terminates TLS and forwards requests over HTTP, have it send
`X-Forwarded-Proto: https` for HTTPS clients and `X-Forwarded-Proto: http` for
HTTP clients. The Farah front controller accepts a single `http` or `https`
value, case-insensitively, for both pages and assets. Missing, invalid,
repeated or comma-separated values leave the request URI unchanged.

The controller keeps the request host, explicit public port, path and query.
It ignores other forwarded headers and omits the backend listener port.
Farah uses the configured sitemap domain for public asset links. This setting
does not redirect requests or force HTTPS.

**Strip or overwrite client-supplied `X-Forwarded-Proto` at the edge proxy.**
If untrusted clients can reach Apache directly, set
`FARAH_TRUST_X_FORWARDED_PROTO=0` to prevent them from choosing the scheme
used in generated links.

### Composer startup modes

`COMPOSER_UPDATE` is case-sensitive. Every Composer invocation uses
`--no-interaction`.

| Mode | Behavior |
| --- | --- |
| `skip` | Start Apache without running Composer |
| `install` | Install locked dependencies without development packages |
| `install-dev` | Install dependencies including development packages |
| `lowest` | Update with `--prefer-lowest`, without development packages |
| `lowest-dev` | Update with `--prefer-lowest`, including development packages |
| `stable` | Update with `--prefer-stable`, without development packages |
| `stable-dev` | Update with `--prefer-stable`, including development packages |

Modes without development packages also use `--optimize-autoloader` and
`--classmap-authoritative`. Unknown modes and Composer failures produce
warnings and allow Apache to start; inspect startup logs when dependencies
are missing. Use `skip` when dependencies are prepared during your own image
build.

### PHP and server defaults

The bundled PHP configuration enables error display and logging, allows up to
1 GiB per upload, and sets a 4 GiB memory limit. Review these settings and access
to the PHP information endpoint for your deployment. Configuration sources are
[`linux/php.ini`](linux/php.ini), [`windows/php.ini`](windows/php.ini),
[`linux/apache.conf`](linux/apache.conf), and
[`windows/apache.conf`](windows/apache.conf).

## Included tools

| Tools | Purpose |
| --- | --- |
| Apache and the selected PHP release | HTTP serving and PHP execution |
| Farah CMS and Composer | Application runtime and dependency management |
| Native `farah` launcher | Server startup and HTTP health probe |
| Git and curl | Source retrieval and HTTP requests |
| ImageMagick | Image processing |
| Firefox | Browser automation; Firefox ESR on Linux |
| UnZip and 7-Zip | Archive handling |
| PowerShell on Windows | Windows automation |

Every active PHP variant installs the latest stable Composer 2 PHAR from
[Composer's official download channel](https://getcomposer.org/download/).
Windows PHP comes directly from the official Windows release archives,
selecting the newest patch in the requested PHP branch and its x64 TS build.
Chocolatey supplies the remaining Windows tools. The same integration
test initializes a project and verifies that `composer exec` exits successfully,
prints the expected output, and leaves stderr empty on every PHP variant.

Included PHP extensions cover curl, DS, GD, Imagick, Intl, Mbstring, MySQL,
parallel, sockets, XML/XSL, Zip, and OPcache. Rebuild without cache to
refresh downloaded extensions.

All Linux PHP versions use [one extension manifest](linux/php-extensions.packages).
Each row contains a module name and an optional fallback archive URL.
The [Linux installer](linux/install-extensions.sh) builds bundled modules with
[install-php-extensions](https://github.com/mlocati/docker-php-extension-installer).
For external modules, it compiles the latest stable PECL source archive
against the image's ZTS PHP and checks that PHP can load it before installation.

DS and Imagick have upstream fallbacks for PHP 8.6 compatibility. The installer
tries the second column only if PECL returns HTTP 404 or the release fails to
configure, compile, or load. Other download errors stop the build. Parallel
has no fallback. Each uncached build tries PECL first, so a compatible release
automatically takes precedence without a manifest change.

The [Windows installer](windows/Install-Php.ps1) reads
[`windows/php-extensions.packages`](windows/php-extensions.packages) and
selects the latest stable official PECL archive matching each constraint,
PHP branch, TS setting, compiler, and x64 architecture. The archive supplies
supporting DLLs. No extension DLLs are stored in this repository. Windows
bundled extensions are enabled in [`windows/php.ini`](windows/php.ini).

All active images include **DS 2**. The bundled application uses **Farah 2**,
installed with `composer require slothsoft/farah` during the build.
If your application uses DS 1, update its Composer requirement to
`"ext-ds": "^2.0"`, replace `Ds\Vector` with `Ds\Seq`, and review custom map
keys that implement `Ds\Hashable` for migration to `Ds\Key`.

The active images no longer include ext-imap. Applications that require it
must migrate to a PHP IMAP client compatible with ZTS; the Slothsoft Unity
migration is tracked in [slothsoft-unity#17](https://github.com/Faulo/slothsoft-unity/issues/17).
Existing NTS extension binaries cannot be loaded into these ZTS images.
Linux applications must use native Linux executables; Wine is not included.

### Firefox automation

Firefox runs headlessly in both image variants. Supply a compatible
`geckodriver` when using WebDriver; the image does not bundle one. The
integration tests provision the driver separately and verify that a fresh
container can open its first browser session, navigate to the bundled PHP
information page, and execute JavaScript.

`MOZ_DISABLE_CONTENT_SANDBOX=1` is an image default for every PHP variant.
It disables Firefox's content-process sandbox for Firefox processes that
inherit the environment. Docker container isolation remains in effect, but
a browser content-process exploit could access resources available to the
browser account, including mounted files and credentials. Windows containers
run as `ContainerAdministrator` by default. Use this browser runtime for
trusted application and fixture testing; Hyper-V isolation provides a
stronger host boundary on Windows.

## Development and tests

The native launcher and its NUnit tests live in [`common/`](common).
With the .NET 9 SDK installed, run the launcher tests without Docker:

```console
dotnet test docker-farah.sln --configuration Release --logger junit
```

The Pester integration tests in [`tests/`](tests) cover installed tools,
PHP versions, ZTS in both CLI and HTTP, native DS and Imagick operations,
parallel runtime execution in both SAPIs, Composer, Firefox's first WebDriver session,
server startup, command overrides, HTTP application roots and bootstrap-relative
file access, absolute autoloader overrides, invalid root errors, page media types, and
the health probe.

Both Dockerfiles use the repository root as their build context.
`PHP_VERSION` defaults to `8.2` in local builds; pass it explicitly to
match a published PHP variant. Build with a container engine matching the
selected platform:

```console
docker --context linux build --build-arg PHP_VERSION=8.6 --tag tmp/farah:latest --file linux/Dockerfile .
```

```console
docker --context windows build --build-arg PHP_VERSION=8.6 --tag tmp/farah:latest --file windows/Dockerfile .
```

To test PHP and Apache independently, add `--target runtime` to a build
command. That stage omits the bundled application and its health check.
Set `COMPOSER_UPDATE=skip` when starting it without an application.

Images are rebuilt on a monthly schedule and when changes are published.
The shared [Docker publication workflow](https://github.com/Faulo/workflows-docker)
reads [`docker.json`](docker.json) for PHP variants, native builds, public tags,
and Docker Hub metadata.

## Support and contributions

Report bugs and feature requests through
[GitHub issues](https://github.com/Faulo/docker-farah/issues). Include the image
tag or digest, PHP version, container OS and architecture, Docker version, and
a minimal reproduction with credentials removed. For Windows issues, include
the isolation mode where relevant.

Contributions are welcome. Add tests for behavior changes, keep shared launcher
code in `common/`, and maintain platform packaging in `linux/` or `windows/`.

## License

The repository's code and documentation are licensed under the
[MIT License](LICENSE). Bundled applications, libraries, and tools retain their
respective licenses.
