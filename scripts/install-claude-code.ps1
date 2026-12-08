function Install-ClaudeCodeMedia {
    param([string]$ClaudeHome, [string]$SkillSource, [string]$BaseUrl, [string]$ApiKey)

    $ClaudeHome = [IO.Path]::GetFullPath($ClaudeHome)
    $settingsPath = Join-Path $ClaudeHome 'settings.json'
    $original = Read-AntigravityConfigBytes $settingsPath
    $utf8 = [Text.UTF8Encoding]::new($false, $true)
    $settings = [PSCustomObject]@{}
    if ($null -ne $original) {
        try { $settings = ConvertFrom-AntigravityJson ($utf8.GetString($original).TrimStart([char]0xFEFF)) }
        catch { throw 'Claude Code settings.json is invalid; existing files were not changed.' }
    }
    if ($settings -isnot [PSCustomObject]) { throw 'Claude Code settings.json must be a JSON object.' }
    if ($null -eq $settings.PSObject.Properties['env']) { Set-AntigravityProperty $settings 'env' ([PSCustomObject]@{}) }
    if ((Get-AntigravityProperty $settings 'env') -isnot [PSCustomObject]) { throw 'Claude Code settings.json env must be a JSON object.' }
    foreach ($name in @('CUMOB_BASE_URL', 'OPENAI_BASE_URL')) { Set-AntigravityProperty $settings.env $name $BaseUrl }
    if ($ApiKey) {
        foreach ($name in @('CUMOB_API_KEY', 'OPENAI_API_KEY')) { Set-AntigravityProperty $settings.env $name $ApiKey }
    }
    $bytes = $utf8.GetBytes((ConvertTo-Json -InputObject $settings -Depth 100 -WarningAction Stop) + "`n")
    $skills = Join-Path $ClaudeHome 'skills'
    $commands = Join-Path $ClaudeHome 'commands'
    $target = Join-Path $skills 'cumob-media-generation'
    $command = Join-Path $commands 'cumob-media.md'
    $nonce = [Guid]::NewGuid().ToString('N')
    $stage = Join-Path $ClaudeHome ".cumob-skill-$nonce"
    $backup = Join-Path $ClaudeHome "backups/cumob-claude-code-$nonce"
    [void][IO.Directory]::CreateDirectory($skills)
    [void][IO.Directory]::CreateDirectory($commands)
    [void][IO.Directory]::CreateDirectory($stage)
    $tempConfig = "$settingsPath.cumob-$nonce.tmp"
    try {
        foreach ($entry in @('SKILL.md', 'scripts', 'vendor-skills', 'video-models.json', 'VERSION', 'LICENSE', 'README.md', 'README.en.md')) {
            $asset = Join-Path $SkillSource $entry
            if (Test-Path -LiteralPath $asset) { Copy-Item -LiteralPath $asset -Destination $stage -Recurse }
        }
        New-PrivateAntigravityFile $tempConfig $bytes
        if (-not [Collections.StructuralComparisons]::StructuralEqualityComparer.Equals($original, (Read-AntigravityConfigBytes $settingsPath))) {
            throw 'Claude Code settings.json changed during installation; quit Claude Code and retry.'
        }
        if ($null -ne $original -or (Test-Path -LiteralPath $target) -or (Test-Path -LiteralPath $command)) {
            [void][IO.Directory]::CreateDirectory($backup)
            if ($null -ne $original) { New-PrivateAntigravityFile (Join-Path $backup 'settings.json') $original }
            if (Test-Path -LiteralPath $command) { Copy-Item -LiteralPath $command -Destination $backup }
            if (Test-Path -LiteralPath $target) { Move-Item -LiteralPath $target -Destination $backup }
            Write-Host "Claude Code backup: $backup"
        }
        try { Move-Item -LiteralPath $stage -Destination $target }
        catch {
            $previous = Join-Path $backup 'cumob-media-generation'
            if (Test-Path -LiteralPath $previous) { Move-Item -LiteralPath $previous -Destination $target }
            throw
        }
        Move-AntigravityConfig $tempConfig $settingsPath
        [IO.File]::WriteAllText($command, "Use the installed cumob-media-generation Skill for image and video requests. Read its SKILL.md and pass the user's arguments to its documented media scripts.`n", $utf8)
    } finally {
        if ([IO.Directory]::Exists($stage)) { [IO.Directory]::Delete($stage, $true) }
        [IO.File]::Delete($tempConfig)
    }
    Write-Host "Claude Code settings: $settingsPath"
    Write-Host "Claude Code media Skill: $target (command: /cumob-media)"
}
