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

    function Remove-TestContainer {
        param(
            [Parameter(Mandatory)]
            [string] $Container
        )

        $result = Get-DockerCommandResult -Context $Context -Arguments @('container', 'inspect', $Container)
        if ($result.ExitCode -eq 0) {
            Invoke-Docker -Context $Context -Arguments @('container', 'rm', '--force', '--volumes', $Container)
        }
    }

    function Install-TestApplication {
        param(
            [Parameter(Mandatory)]
            [string] $Container
        )

        $applicationDirectory = $Os -eq 'windows' ? 'C:/www/' : '/var/www/'
        $composer = $Os -eq 'windows' ? 'composer.exe' : 'composer'
        $fixture = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../test-files/application'))

        Invoke-Docker -Context $Context -Arguments @('cp', (Join-Path $fixture '.'), "${Container}:${applicationDirectory}")
        Invoke-Docker -Context $Context -Arguments @('start', $Container)
        Invoke-Docker -Context $Context -Arguments @('exec', $Container, $composer, 'dump-autoload', '--no-interaction', '--optimize')
    }

    function Get-ResponseStatus {
        param(
            [Parameter(Mandatory)]
            [string] $Container,

            [Parameter(Mandatory)]
            [string] $Path,

            [switch] $Retry
        )

        $nullDevice = $Os -eq 'windows' ? 'NUL' : '/dev/null'
        $arguments = @('exec', $Container, 'curl', '--silent')
        if ($Retry) {
            $arguments += @('--retry', '30', '--retry-connrefused', '--retry-delay', '1')
        } else {
            $arguments += '--show-error'
        }
        $arguments += @('--output', $nullDevice, '--write-out', '%{http_code}', "http://localhost$Path")
        return Invoke-DockerOutput -Context $Context -Arguments $arguments
    }

    function Get-ResponseBody {
        param(
            [Parameter(Mandatory)]
            [string] $Container,

            [Parameter(Mandatory)]
            [string] $Path,

            [string[]] $Headers = @()
        )

        $arguments = @('exec', $Container, 'curl', '--fail', '--silent', '--show-error')
        foreach ($header in $Headers) {
            $arguments += @('--header', $header)
        }
        return Invoke-DockerOutput -Context $Context -Arguments ($arguments + "http://localhost$Path")
    }

    function Get-ResponseMediaType {
        param(
            [Parameter(Mandatory)]
            [string] $Container,

            [Parameter(Mandatory)]
            [string] $Path
        )

        $nullDevice = $Os -eq 'windows' ? 'NUL' : '/dev/null'
        $contentType = Invoke-DockerOutput -Context $Context -Arguments @(
            'exec', $Container, 'curl', '--fail', '--silent', '--show-error',
            '--output', $nullDevice, '--write-out', '%{content_type}', "http://localhost$Path"
        )
        return $contentType.Split(';', 2)[0].Trim()
    }
}

Describe "Farah runtime [$Os, PHP $Variant]" {
    BeforeAll {
        $configJson = Invoke-DockerOutput -Context $Context -Arguments @(
            'image', 'inspect', '--format', '{{json .Config}}', $Image
        )
        $config = $configJson | ConvertFrom-Json
        $entrypointProperty = $config.PSObject.Properties['Entrypoint']
        $healthcheckProperty = $config.PSObject.Properties['Healthcheck']
        $entrypoint = @(if ($entrypointProperty) { $entrypointProperty.Value })
        $healthcheck = @(if ($healthcheckProperty) { $healthcheckProperty.Value.Test })
    }

    It 'does not declare an entrypoint' {
        $entrypoint.Count | Should -Be 0
    }

    It 'declares the complete server command' {
        @($config.Cmd) | Should -Be @('farah', 'serve')
    }

    It 'declares the launcher health probe' {
        $healthcheck | Should -Be @('CMD', 'farah', 'health')
    }

    It 'lets a Jenkins keeper command replace Farah startup' {
        $keeper = $Os -eq 'windows' ? 'cmd.exe' : 'cat'
        $shell = $Os -eq 'windows' ? 'cmd.exe' : 'sh'
        if ($Os -eq 'windows') {
            $shellArguments = @('/S', '/C', 'echo keeper-ok')
        } else {
            $shellArguments = @('-c', 'printf keeper-ok')
        }
        $container = $null

        try {
            $container = Invoke-DockerOutput -Context $Context -RunArguments $DockerRunArguments -Arguments @(
                'run', '--detach', '--tty', $Image, $keeper
            )
            $running = Invoke-DockerOutput -Context $Context -Arguments @(
                'container', 'inspect', '--format', '{{.State.Running}}', $container
            )
            $execArguments = @('exec', $container, $shell) + $shellArguments
            $output = Invoke-DockerOutput -Context $Context -Arguments $execArguments

            $running | Should -Be 'true'
            $output | Should -Be 'keeper-ok'
        } finally {
            if ($container) {
                Remove-TestContainer $container
            }
        }
    }

    It "provides PHP $Variant" {
        $expectedVariant = $Variant -eq 'latest' ? '8.6' : $Variant
        
        $version = Invoke-DockerOutput -Context $Context -RunArguments $DockerRunArguments -Arguments @(
            'run', '--rm', $Image,
            'php', '-r', "echo PHP_MAJOR_VERSION, '.', PHP_MINOR_VERSION;"
        )

        $version | Should -Be $expectedVariant
    }

    It 'satisfies the platform runtime contract' {
        if ($Os -eq 'linux') {
            Invoke-Docker -Context $Context -RunArguments $DockerRunArguments -Arguments @('run', '--rm', $Image, 'grep', '--fixed-strings', 'VERSION_CODENAME=trixie', '/etc/os-release')
        }
		
        if ($Os -eq 'windows') {
			$powerShellMajor = Invoke-DockerOutput -Context $Context -RunArguments $DockerRunArguments -Arguments @(
				'run', '--rm', $Image,
				'pwsh', '-NoLogo', '-NoProfile', '-Command', '(Get-Host).Version.Major'
			)
			$powerShellMajor | Should -Be '7'

            foreach ($package in @('powershell-core', 'firefox', 'vcredist140')) {
				$installed = Invoke-DockerOutput -Context $Context -RunArguments $DockerRunArguments -Arguments @(
					'run', '--rm', $Image,
					'choco', 'list', '--local-only', '--exact', $package, '--limit-output'
				)
				$installed.ToLowerInvariant() | Should -Match "^$([Regex]::Escape($package.ToLowerInvariant()))\|"
			}
		}
    }

    It 'runs Firefox from a fresh process' {
        $version = Invoke-DockerOutput -Context $Context -RunArguments $DockerRunArguments -Arguments @(
            'run', '--rm', $Image, 'firefox', '--version'
        )

        $version | Should -Match 'Mozilla Firefox'
    }

    It 'executes a Composer project command with exact stdout and empty stderr' {
        $keeper = $Os -eq 'windows' ? 'cmd.exe' : 'cat'
        $workDirectory = $Os -eq 'windows' ? 'C:/Windows/Temp' : '/tmp'
        $composer = $Os -eq 'windows' ? 'composer.exe' : 'composer'
        $container = $null
        try {
            $container = Invoke-DockerOutput -Context $Context -RunArguments $DockerRunArguments -Arguments @(
                'run', '--detach', '--tty', '--workdir', $workDirectory,
                '--env', 'COMPOSER_ROOT_VERSION=1.0.0', $Image, $keeper
            )
            Invoke-Docker -Context $Context -Arguments @(
                'exec', $container, $composer, 'init', '--no-interaction',
                '--name=farah/composer-test', '--description=Composer integration test', '--license=MIT'
            )

            $startInfo = [Diagnostics.ProcessStartInfo]::new('docker')
            $startInfo.UseShellExecute = $false
            $startInfo.RedirectStandardOutput = $true
            $startInfo.RedirectStandardError = $true
            foreach ($argument in @('--context', $Context, 'exec', $container, $composer, 'exec', '--', 'php', '-r', 'echo "ok";')) {
                $startInfo.ArgumentList.Add($argument)
            }
            $process = [Diagnostics.Process]::Start($startInfo)
            try {
                $stdout = $process.StandardOutput.ReadToEndAsync()
                $stderr = $process.StandardError.ReadToEndAsync()
                $process.WaitForExit()

                $process.ExitCode | Should -Be 0 -Because $stderr.Result
                $stdout.Result | Should -BeExactly "ok"
                $stderr.Result | Should -BeExactly ''
            } finally {
                $process.Dispose()
            }
        } finally {
            if ($container) {
                Remove-TestContainer $container
            }
        }
    }

    It 'provides Composer 2' {
        $version = Invoke-DockerOutput -Context $Context -RunArguments $DockerRunArguments -Arguments @(
            'run', '--rm', $Image, 'composer', '--version'
        )
        $version | Should -Match 'Composer(?: version)? 2\.'
    }
}

Describe "Farah HTTP behavior [$Os, PHP $Variant]" {
    Context 'with forwarded protocol support <Mode>' -ForEach @(
        @{
            Mode = 'default'
            Environment = @()
            Cases = @(
                @{ Scenario = 'HTTPS'; Values = @('https'); Scheme = 'https' }
                @{ Scenario = 'mixed case'; Values = @('HtTpS'); Scheme = 'https' }
                @{ Scenario = 'HTTP'; Values = @('http'); Scheme = 'http' }
                @{ Scenario = 'absent'; Values = @(); Scheme = 'http' }
                @{ Scenario = 'invalid'; Values = @('ftp'); Scheme = 'http' }
                @{ Scenario = 'comma-separated'; Values = @('https, http'); Scheme = 'http' }
                @{ Scenario = 'repeated'; Values = @('https', 'https'); Scheme = 'http' }
            )
        }
        @{
            Mode = 'disabled'
            Environment = @('--env', 'FARAH_TRUST_X_FORWARDED_PROTO=0')
            Cases = @(
                @{ Scenario = 'HTTPS'; Values = @('https'); Scheme = 'http' }
            )
        }
    ) {
        BeforeAll {
            $container = $null
            $arguments = @('create', '--env', 'COMPOSER_UPDATE=skip') + $Environment + $Image
            $container = Invoke-DockerOutput -Context $Context -RunArguments $DockerRunArguments -Arguments $arguments
            Install-TestApplication $container
            Get-ResponseStatus -Container $container -Path '/request/' -Retry | Should -Be '200'
        }

        AfterAll {
            if ($container) {
                Remove-TestContainer $container
            }
        }

        It 'uses <Scheme> for asset and page requests with <Scenario> X-Forwarded-Proto' -ForEach $Cases {
            $headers = @('Host: example.org', 'X-Forwarded-Host: ignored.test', 'X-Forwarded-Port: 9999')
            foreach ($value in $Values) {
                $headers += "X-Forwarded-Proto: $value"
            }
            foreach ($path in @('/slothsoft@farah/current-request?x=a%2Fb&y=2', '/request/?page=1')) {
                [xml] $request = Get-ResponseBody -Container $container -Path $path -Headers $headers
                $request.DocumentElement.GetAttribute('href') | Should -BeExactly "${Scheme}://example.org$path"
            }
        }

        It 'keeps the configured sitemap domain with <Scenario> X-Forwarded-Proto' -ForEach $Cases {
            $headers = @('Host: example.org')
            foreach ($value in $Values) {
                $headers += "X-Forwarded-Proto: $value"
            }
            [xml] $sitemap = Get-ResponseBody -Container $container -Path '/slothsoft@farah/current-sitemap' -Headers $headers
            $sitemap.DocumentElement.GetAttribute('url') | Should -BeExactly "${Scheme}://localhost/"
            $sitemap.SelectSingleNode('//*[@uri="/request/"]').GetAttribute('url') | Should -BeExactly "${Scheme}://localhost/request/"
        }

        It 'preserves an explicit public port' {
            $headers = @('Host: example.org:8443', 'X-Forwarded-Proto: https')
            [xml] $request = Get-ResponseBody -Container $container -Path '/request/' -Headers $headers
            $scheme = $Mode -eq 'default' ? 'https' : 'http'
            $request.DocumentElement.GetAttribute('href') | Should -BeExactly "${scheme}://example.org:8443/request/"
        }
    }

    Context 'with FARAH_PAGE_TYPE=<PageType>' -ForEach @(
        @{ PageType = 'xml'; ExpectedMediaType = 'application/xhtml+xml' }
        @{ PageType = 'html'; ExpectedMediaType = 'text/html' }
    ) {
        BeforeAll {
            $container = $null
            $container = Invoke-DockerOutput -Context $Context -RunArguments $DockerRunArguments -Arguments @(
                'create',
                '--env', 'COMPOSER_UPDATE=skip',
                '--env', "FARAH_PAGE_TYPE=$PageType",
                $Image
            )
            Install-TestApplication $container

            try {
                Get-ResponseStatus -Container $container -Path '/' -Retry | Out-Null
            } catch {
                $logs = Get-DockerCommandResult -Context $Context -Arguments @('logs', $container)
                Write-Host ($logs.Output | Out-String)
                throw "$Image did not start serving HTTP"
            }
        }

        AfterAll {
            if ($container) {
                Remove-TestContainer $container
            }
        }

        It 'serves <Path> with the configured media type' -ForEach @(
            @{ Path = '/phpinfo/' }
            @{ Path = '/consumer-sitemap/' }
        ) {
            Get-ResponseStatus -Container $container -Path $Path | Should -Be '200'
            Get-ResponseMediaType -Container $container -Path $Path | Should -Be $ExpectedMediaType
        }

        It 'serves PHP information' {
            $phpInfo = Get-ResponseBody -Container $container -Path '/phpinfo/'

            $phpInfo | Should -Match '<title>PHP'
            $phpInfo | Should -Match 'phpinfo\(\)'
        }

        It 'passes the launcher health probe' {
            Invoke-Docker -Context $Context -Arguments @('exec', $container, 'farah', 'health')
        }

        It 'reports the expected application statuses' {
            Get-ResponseStatus -Container $container -Path '/' | Should -Be '501'
            Get-ResponseStatus -Container $container -Path '/AboutMe/' | Should -Be '410'
        }
    }
}
