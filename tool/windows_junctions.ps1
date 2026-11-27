# Local build helper when Windows does not grant symbolic-link privileges.
# Junctions point only to the dependency cache already resolved by Flutter.
$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$metadata = Get-Content -LiteralPath (Join-Path $projectRoot '.flutter-plugins-dependencies') -Raw | ConvertFrom-Json
foreach ($platformName in @('windows', 'linux')) {
    $linkRoot = Join-Path $projectRoot "$platformName\flutter\ephemeral\.plugin_symlinks"
    New-Item -ItemType Directory -Path $linkRoot -Force | Out-Null
    foreach ($plugin in $metadata.plugins.$platformName) {
        $linkPath = Join-Path $linkRoot $plugin.name
        if (-not (Test-Path -LiteralPath $linkPath)) {
            New-Item -ItemType Junction -Path $linkPath -Target $plugin.path | Out-Null
        }
    }
}
