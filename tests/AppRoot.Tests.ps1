[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester binds shared image data in separate script blocks.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares setup values with assertion script blocks.')]
param(
    [Parameter(Mandatory)]
    [string] $Namespace,
    [Parameter(Mandatory)]
    [string] $Name,
    [Parameter(Mandatory)]
    [string] $Variant,
    [Parameter(Mandatory)]
    [string] $Context,
    [Parameter(Mandatory)]
    [string] $Image,
    [Parameter(Mandatory)]
    [string] $Os,
    [Parameter(Mandatory)]
    [AllowEmptyCollection()]
    [string[]] $DockerRunArguments
)

BeforeAll {
    . (Join-Path $PSScriptRoot '../.jenkins/Docker.ps1')
    $defaultRoot = $Os -eq 'windows' ? 'C:/www' : '/var/www'
    $customRoot = $Os -eq 'windows' ? 'C:/custom-app' : '/custom-app'
    $controllerRoot = $Os -eq 'windows' ? 'C:/farah' : '/farah'
    $composer = $Os -eq 'windows' ? 'composer.exe' : 'composer'
    $fixture = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../test-files/app-root'))
}

Describe "Application root image defaults [$Context, $Image]" {
    It 'declares the platform root and a relative autoloader' {
        $config = Invoke-DockerOutput -Context $Context -Arguments @('image', 'inspect', '--format', '{{json .Config}}', $Image) | ConvertFrom-Json
        $config.Env | Should -Contain "FARAH_APP_ROOT=$defaultRoot"
        $config.Env | Should -Contain 'FARAH_AUTOLOAD_FILE=vendor/autoload.php'
    }

    It 'does not provision application cache or data directories beside the front controller' {
        $probe = 'exit(is_dir($argv[1] . "/.cache") || is_dir($argv[1] . "/.data") ? 1 : 0);'
        Invoke-Docker -Context $Context -RunArguments $DockerRunArguments -Arguments @('run', '--rm', $Image, 'php', '-r', $probe, $controllerRoot)
    }
}

Describe "Application root HTTP contract [$Context, $Image]" {
    Context '<Layout>' -ForEach @(
        @{ Layout = 'default root'; Custom = $false; Absolute = $false; Invalid = $false; Preserve = $false; Unset = $false }
        @{ Layout = 'custom root'; Custom = $true; Absolute = $false; Invalid = $false; Preserve = $false; Unset = $false }
        @{ Layout = 'absolute autoloader outside the custom root'; Custom = $true; Absolute = $true; Invalid = $false; Preserve = $false; Unset = $false }
        @{ Layout = 'invalid root'; Custom = $false; Absolute = $true; Invalid = $true; Preserve = $false; Unset = $false }
        @{ Layout = 'unset root'; Custom = $false; Absolute = $true; Invalid = $false; Preserve = $true; Unset = $true }
        @{ Layout = 'empty root'; Custom = $false; Absolute = $true; Invalid = $false; Preserve = $true; Unset = $false }
    ) {
        BeforeAll {
            $container = $null
            $appRoot = $Preserve ? $controllerRoot : ($Custom ? $customRoot : $defaultRoot)
            $environment = @('--env', 'COMPOSER_UPDATE=skip')
            if ($Custom -or $Invalid) {
                $configuredRoot = $Invalid ? "$customRoot/missing" : $appRoot
                $environment += @('--env', "FARAH_APP_ROOT=$configuredRoot")
            }
            if ($Absolute) {
                $environment += @('--env', "FARAH_AUTOLOAD_FILE=$defaultRoot/vendor/autoload.php")
            }
            if ($Preserve) {
                $environment += @('--env', ($Unset ? 'FARAH_APP_ROOT' : 'FARAH_APP_ROOT='))
            }
            # A bare --env removes the image default when the Docker client has no value.
            $inheritedRoot = [Environment]::GetEnvironmentVariable('FARAH_APP_ROOT', 'Process')
            try {
                if ($Unset) { [Environment]::SetEnvironmentVariable('FARAH_APP_ROOT', $null, 'Process') }
                $container = Invoke-DockerOutput -Context $Context -RunArguments $DockerRunArguments -Arguments (@('run', '--detach') + $environment + @($Image))
            } finally {
                if ($Unset) { [Environment]::SetEnvironmentVariable('FARAH_APP_ROOT', $inheritedRoot, 'Process') }
            }
            # Generate a real Composer files bootstrap, without downloading dependencies.
            Invoke-Docker -Context $Context -Arguments @('cp', (Join-Path $fixture '.'), "${container}:$defaultRoot/")
            Invoke-Docker -Context $Context -Arguments @('exec', $container, $composer, 'dump-autoload', '--no-interaction', '--working-dir', $defaultRoot)
            if ($Preserve) {
                Invoke-Docker -Context $Context -Arguments @('cp', (Join-Path $fixture '.'), "${container}:$appRoot/")
            }
            if ($Custom) {
                Invoke-Docker -Context $Context -Arguments @('exec', $container, 'php', '-r', 'mkdir($argv[1], 0777, true);', $appRoot)
                Invoke-Docker -Context $Context -Arguments @('cp', (Join-Path $fixture '.'), "${container}:$appRoot/")
                if (-not $Absolute) {
                    Invoke-Docker -Context $Context -Arguments @('exec', $container, $composer, 'dump-autoload', '--no-interaction', '--working-dir', $appRoot)
                }
            }
            $response = Invoke-DockerOutput -Context $Context -Arguments @(
                'exec', $container, 'curl', '--silent', '--show-error', '--retry', '30', '--retry-connrefused', '--retry-delay', '1',
                '--write-out', '\nHTTP_STATUS:%{http_code}', 'http://localhost/app-root-contract'
            )
        }

        AfterAll {
            if ($container) {
                Invoke-Docker -Context $Context -Arguments @('container', 'rm', '--force', '--volumes', $container)
            }
        }

        It 'enters the configured root before Composer bootstrap or reports the root error first' {
            if ($Invalid) {
                $response | Should -Match 'HTTP_STATUS:500$'
                $response | Should -Match 'FARAH_APP_ROOT'
                $response | Should -Not -Match 'app-root-bootstrap|Failed opening required'
            } else {
                $response | Should -Match 'HTTP_STATUS:200$'
                $body = ($response -replace '\s*HTTP_STATUS:200$', '') | ConvertFrom-Json
                $body.cwd | Should -Be $appRoot
                $body.fixture.Trim() | Should -BeExactly 'project-relative fixture'
                $body.bootstrap | Should -BeExactly 'app-root-bootstrap'
            }
        }
    }
}
