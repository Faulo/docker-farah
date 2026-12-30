[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('8.2', '8.3', '8.4', '8.5', '8.6')]
    [string] $Version,

    [string] $ExtensionManifest = 'C:/build/php-extensions.packages'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$phpDirectory = 'C:/tools/php'
$downloadDirectory = 'C:/build/downloads'
New-Item -ItemType Directory -Path $phpDirectory, $downloadDirectory -Force | Out-Null

$releases = Invoke-RestMethod 'https://downloads.php.net/~windows/releases/releases.json'
$release = $releases.PSObject.Properties[$Version].Value
$builds = @($release.PSObject.Properties | Where-Object { $_.Name -match '^ts-vs\d+-x64$' })
if ($builds.Count -ne 1) { throw "Expected one official x64 TS PHP $Version build" }
$build = $builds[0]
$compiler = ($build.Name -split '-')[1]
$phpArchive = Join-Path $downloadDirectory 'php.zip'
Write-Output "Installing official PHP $($release.version) $($build.Name)"
Invoke-WebRequest -UseBasicParsing -Uri ("https://downloads.php.net/~windows/releases/" + $build.Value.zip.path) -OutFile $phpArchive
Expand-Archive -LiteralPath $phpArchive -DestinationPath $phpDirectory -Force
Invoke-WebRequest -UseBasicParsing -Uri 'https://curl.se/ca/cacert.pem' -OutFile "$phpDirectory/cacert.pem"

$machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
[Environment]::SetEnvironmentVariable('Path', ($phpDirectory + ';' + $machinePath), 'Machine')
$env:Path = $phpDirectory + ';' + $env:Path
& "$phpDirectory/php.exe" -n -r 'exit(PHP_ZTS ? 0 : 1);'
if ($LASTEXITCODE -ne 0) { throw 'The downloaded PHP runtime is not ZTS' }

foreach ($specification in Get-Content -LiteralPath $ExtensionManifest) {
    $specification = $specification.Trim()
    if ($specification -eq '' -or $specification.StartsWith('#')) { continue }
    if ($specification -notmatch '^(?<extension>[a-z][a-z0-9_]*)(-\^(?<major>\d+)@stable)?$') {
        throw "Invalid extension specification: $specification"
    }
    $extension = $Matches.extension
    $major = if ($Matches.ContainsKey('major')) { $Matches['major'] } else { '' }
    [xml] $metadata = (Invoke-WebRequest -UseBasicParsing -Uri "https://pecl.php.net/rest/r/$extension/allreleases.xml").Content
    $versions = @($metadata.a.r | Where-Object {
        $_.s -eq 'stable' -and $_.v -match '^\d+\.\d+\.\d+$' -and
            ($major -eq '' -or ([version]$_.v).Major -eq [int]$major)
    } | Sort-Object { [version]$_.v } -Descending)

    $archiveUri = $null
    foreach ($candidate in $versions) {
        $directoryUri = "https://downloads.php.net/~windows/pecl/releases/$extension/$($candidate.v)/"
        try {
            $listing = Invoke-WebRequest -UseBasicParsing -Uri $directoryUri
        } catch {
            if ($_.Exception.Response.StatusCode -eq 404) { continue }
            throw
        }
        $pattern = '^php_' + [regex]::Escape($extension + '-' + $candidate.v + '-' + $Version + '-ts-' + $compiler + '-x64.zip') + '$'
        $archives = @($listing.Links.href | Where-Object { $_ -match $pattern })
        if ($archives.Count -gt 1) { throw "Ambiguous archive for $specification / PHP $Version" }
        if ($archives.Count -eq 1) {
            $archiveUri = $directoryUri + $archives[0]
            break
        }
    }
    if (-not $archiveUri) { throw "No stable compatible Windows TS build for $specification / PHP $Version / $compiler" }

    Write-Output "Installing $archiveUri"
    $archive = Join-Path $downloadDirectory "$extension.zip"
    $extracted = Join-Path $downloadDirectory $extension
    Invoke-WebRequest -UseBasicParsing -Uri $archiveUri -OutFile $archive
    Expand-Archive -LiteralPath $archive -DestinationPath $extracted -Force
    $extensionDll = Join-Path $extracted "php_$extension.dll"
    if (-not (Test-Path -LiteralPath $extensionDll -PathType Leaf)) { throw "Missing php_$extension.dll in $archiveUri" }
    Copy-Item -LiteralPath $extensionDll -Destination "$phpDirectory/ext/" -Force
    foreach ($dependency in Get-ChildItem -LiteralPath $extracted -Filter '*.dll' -File) {
        if ($dependency.Name -eq "php_$extension.dll") { continue }
        $destination = Join-Path $phpDirectory $dependency.Name
        # Keep the core PHP libraries when an extension archive bundles its own copy.
        if (-not (Test-Path -LiteralPath $destination)) {
            Copy-Item -LiteralPath $dependency.FullName -Destination $destination
        }
    }
    Add-Content -LiteralPath "$phpDirectory/php.ini" -Value "extension=php_$extension.dll"
}

if (Test-Path -LiteralPath "$phpDirectory/ext/php_opcache.dll") {
    Add-Content -LiteralPath "$phpDirectory/php.ini" -Value 'zend_extension=php_opcache.dll'
}
& "$phpDirectory/php.exe" -v
if ($LASTEXITCODE -ne 0) { throw 'PHP startup check failed' }
