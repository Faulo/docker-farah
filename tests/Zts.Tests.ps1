[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester binds shared image data in separate script blocks.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares the runtime result between setup and assertion script blocks.')]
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
}

Describe "ZTS extension behavior [$Context, PHP $Variant]" {
    BeforeAll {
        $container = Invoke-DockerOutput -Context $Context -RunArguments $DockerRunArguments -Arguments @(
            'create', '--env', 'COMPOSER_UPDATE=skip', $Image
        )
        $scriptPath = $Os -eq 'windows' ? 'C:/www/html/runtime-contract.php' : '/var/www/html/runtime-contract.php'
        $fixture = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../test-files/runtime-contract.php'))
        Invoke-Docker -Context $Context -Arguments @('cp', $fixture, "${container}:$scriptPath")
        Invoke-Docker -Context $Context -Arguments @('start', $container)
    }

    AfterAll {
        if ($container) {
            Invoke-Docker -Context $Context -Arguments @('container', 'rm', '--force', '--volumes', $container)
        }
    }

    Context '<Sapi>' -ForEach @(
        @{ Sapi = 'CLI' }
        @{ Sapi = 'HTTP' }
    ) {
        BeforeAll {
            $arguments = if ($Sapi -eq 'CLI') {
                @('exec', $container, 'php', $scriptPath)
            } else {
                @('exec', $container, 'curl', '--fail', '--silent', '--retry', '30', '--retry-connrefused', '--retry-delay', '1', 'http://localhost/runtime-contract.php')
            }
            $result = Invoke-DockerOutput -Context $Context -Arguments $arguments | ConvertFrom-Json
        }

        It 'runs ZTS PHP' {
            $result.zts | Should -BeTrue
        }

        It 'uses native DS collections' {
            $result.dsMajor | Should -Be 2
            @($result.sequence) | Should -Be @(1, 2, 3)
        }

        It 'creates images with Imagick' {
            $result.dimensions.width | Should -Be 2
            $result.dimensions.height | Should -Be 3
        }

        It 'executes and joins a parallel runtime' {
            $result.parallel | Should -Be 42
        }
    }
}
