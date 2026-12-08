$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$root = Split-Path -Parent $PSScriptRoot
$temp = Join-Path ([IO.Path]::GetTempPath()) ('cumob-antigravity-test-' + [Guid]::NewGuid().ToString('N'))
$env:ANTIGRAVITY_CONFIG_PATH = Join-Path $temp 'agy/config.json'
$env:CODEX_HOME = Join-Path $temp 'codex'
$env:CUMOB_BASE_URL = 'https://api.cumob.cn/v1'
$env:CUMOB_TEST_EXPECTED_KEY = 'test-antigravity-key'
$env:CUMOB_INSTALL_API_KEY = $env:CUMOB_TEST_EXPECTED_KEY
$env:CUMOB_TEST_REQUESTS = Join-Path $temp 'requests.log'
$env:CUMOB_SKILL_SOURCE_DIR = Join-Path $temp 'skill'
$env:CUMOB_TEST_MODE = ''

try {
    Add-Type -AssemblyName System.Net.Http
    $fixture = Join-Path $PSScriptRoot 'CatalogFixtureHandler.cs'
    if ($PSVersionTable.PSEdition -eq 'Desktop') { Add-Type -Path $fixture -ReferencedAssemblies 'System.Net.Http' }
    else { Add-Type -Path $fixture }
    $source = [IO.File]::ReadAllText((Join-Path $root 'install.ps1'))
    $tokens = $null; $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseInput($source, [ref]$tokens, [ref]$errors)
    if ($errors.Count) { throw 'Installer has PowerShell syntax errors.' }
    $factory = $ast.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'New-CumobCatalogHttpClient' }, $true)
    $replacement = 'function New-CumobCatalogHttpClient { return [Net.Http.HttpClient]::new([CumobCatalogFixtureHandler]::new()) }'
    $source = $source.Remove($factory.Extent.StartOffset, $factory.Extent.EndOffset - $factory.Extent.StartOffset).Insert($factory.Extent.StartOffset, $replacement)
    New-Item -ItemType Directory -Force -Path (Split-Path $env:ANTIGRAVITY_CONFIG_PATH), (Join-Path $temp 'scripts') | Out-Null
    Copy-Item -LiteralPath (Join-Path $root 'scripts/configure-antigravity.ps1') -Destination (Join-Path $temp 'scripts')
    Copy-Item -LiteralPath (Join-Path $root 'scripts/install-client-media.mjs') -Destination (Join-Path $temp 'scripts')
    & node (Join-Path $PSScriptRoot 'create-media-fixture.mjs') $env:CUMOB_SKILL_SOURCE_DIR
    if ($LASTEXITCODE -ne 0) { throw 'Could not create media fixture.' }
    $installer = Join-Path $temp 'install.ps1'
    [IO.File]::WriteAllText($installer, $source, [Text.UTF8Encoding]::new($true))

    & $installer -Target antigravity -NoPrompt -DryRun
    if ((Test-Path $env:ANTIGRAVITY_CONFIG_PATH) -or (Test-Path $env:CUMOB_TEST_REQUESTS)) { throw 'Dry run accessed the API or wrote config.' }
    $seed = '{"plugins":{"swarm":{"enabled":false}},"sidecars":{},"userSettings":{"permissionPreset":"preserve"},"gateway":{"additional":true},"models":{"extra":[1,2]}}'
    [IO.File]::WriteAllText($env:ANTIGRAVITY_CONFIG_PATH, $seed)
    $output = & $installer -Target antigravity -NoPrompt 6>&1 | Out-String
    if ($output.Contains($env:CUMOB_INSTALL_API_KEY)) { throw 'Installer output leaked a key.' }
    if (Test-Path $env:CODEX_HOME) { throw 'Antigravity-only install wrote Codex files.' }
    if (-not (Test-Path -LiteralPath (Join-Path (Split-Path $env:ANTIGRAVITY_CONFIG_PATH) 'skills/cumob-media-generation/scripts/generate-antigravity.mjs'))) {
        throw 'Antigravity Skill was not installed.'
    }
    $configText = [IO.File]::ReadAllText($env:ANTIGRAVITY_CONFIG_PATH)
    $config = $configText | ConvertFrom-Json
    if ($config.gateway.url -cne 'https://api.cumob.cn' -or $config.gateway.wireProtocol -cne 'genai' -or
        $config.gateway.enabled -ne $true -or $config.gateway.apiKey -cne $env:CUMOB_INSTALL_API_KEY -or
        $config.models.defaultModelId -cne 'gemini-4-argon') { throw 'Incorrect managed settings.' }
    if ($config.plugins.swarm.enabled -ne $false -or $config.userSettings.permissionPreset -ne 'preserve' -or
        -not $config.gateway.additional -or $config.models.extra.Count -ne 2) { throw 'Unrelated settings were not preserved.' }
    $requests = [IO.File]::ReadAllLines($env:CUMOB_TEST_REQUESTS)
    if ($requests.Count -ne 3 -or $requests[1] -ne 'https://api.cumob.cn/v1beta/models?pageSize=1000&pageToken=next' -or
        $requests[2] -ne 'https://api.cumob.cn/v1beta/models/gemini-4-argon') { throw 'Wrong Gemini discovery requests.' }
    $backups = @(Get-ChildItem -LiteralPath (Split-Path $env:ANTIGRAVITY_CONFIG_PATH) -Filter 'config.cumob-backup-*.json')
    if ($backups.Count -ne 1 -or [IO.File]::ReadAllText($backups[0].FullName) -cne $seed) { throw 'Backup was missing or changed.' }
    if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
        $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        foreach ($f in @($env:ANTIGRAVITY_CONFIG_PATH, $backups[0].FullName)) {
            $acl = Get-Acl -LiteralPath $f
            $rules = $acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])
            if (-not $acl.AreAccessRulesProtected -or $rules.Count -ne 1 -or $rules[0].IdentityReference.Value -ne $sid) {
                throw 'Antigravity config or backup did not get a private ACL.'
            }
        }
    }

    $env:CUMOB_INSTALL_API_KEY = ''
    $env:CUMOB_BASE_URL = ''
    & $installer -Target antigravity -NoPrompt 6>$null
    if ([IO.File]::ReadAllText($env:ANTIGRAVITY_CONFIG_PATH) -cne $configText) { throw 'Reinstall changed an identical config.' }

    function Assert-InstallFailure([string]$Expected) {
        $before = [IO.File]::ReadAllText($env:ANTIGRAVITY_CONFIG_PATH)
        $failure = $null
        try { & $installer -Target antigravity -NoPrompt 6>$null } catch { $failure = $_.Exception.Message }
        if ($failure -notmatch $Expected -or $failure.Contains($env:CUMOB_TEST_EXPECTED_KEY)) { throw 'Install failed incorrectly or leaked a key.' }
        if ([IO.File]::ReadAllText($env:ANTIGRAVITY_CONFIG_PATH) -cne $before) { throw 'Failed installation changed Antigravity config.' }
    }
    foreach ($case in @(@('401', 'HTTP 401'), @('redirect', 'HTTP 302'), @('timeout', 'timeout'),
            @('invalid-json', 'valid JSON'), @('empty', 'No usable'), @('oversize', '1 MiB'), @('wrong-detail', 'could not be verified'))) {
        $env:CUMOB_TEST_MODE = $case[0]
        Assert-InstallFailure $case[1]
    }
    $env:CUMOB_BASE_URL = 'https://api.cumob.com'
    Assert-InstallFailure 'Provide a CUMOB API Key'
    $env:CUMOB_INSTALL_API_KEY = $env:CUMOB_TEST_EXPECTED_KEY
    $env:CUMOB_TEST_MODE = 'fallback'
    & $installer -Target antigravity -NoPrompt 6>$null
    if ((Get-Content -LiteralPath $env:ANTIGRAVITY_CONFIG_PATH -Raw | ConvertFrom-Json).models.defaultModelId -ne 'gemini-first-chat') {
        throw 'First usable model fallback failed.'
    }
    $env:CUMOB_TEST_MODE = ''
    & $installer -Target antigravity -NoPrompt 6>$null
    if ((Get-Content -LiteralPath $env:ANTIGRAVITY_CONFIG_PATH -Raw | ConvertFrom-Json).models.defaultModelId -ne 'gemini-first-chat') {
        throw 'Existing valid model was not kept.'
    }
    [IO.File]::WriteAllText($env:ANTIGRAVITY_CONFIG_PATH, '{"gateway":{"url":"https://example.invalid"}}')
    Assert-InstallFailure 'not replaced'
    & $installer -Target antigravity -NoPrompt -ReplaceAntigravityGateway 6>$null
    [IO.File]::WriteAllText($env:ANTIGRAVITY_CONFIG_PATH, '{invalid-json}')
    Assert-InstallFailure 'invalid JSON'
    Write-Host 'Antigravity PowerShell installer tests passed.'
} finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
    foreach ($name in @('ANTIGRAVITY_CONFIG_PATH', 'CODEX_HOME', 'CUMOB_BASE_URL', 'CUMOB_TEST_EXPECTED_KEY',
            'CUMOB_INSTALL_API_KEY', 'CUMOB_TEST_REQUESTS', 'CUMOB_SKILL_SOURCE_DIR', 'CUMOB_TEST_MODE')) {
        Remove-Item "Env:$name" -ErrorAction SilentlyContinue
    }
}
