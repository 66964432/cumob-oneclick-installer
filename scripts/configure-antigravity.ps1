# Antigravity-only helpers. Dot-sourced by install.ps1 only for this target.

function Get-AntigravityOrigin {
    param([string]$Url)
    if ($Url.TrimEnd('/') -cmatch '^(https://api\.cumob\.(?:com|cn))(?:/v1)?$') { return $Matches[1] }
    return ''
}

function ConvertFrom-AntigravityJson {
    param([string]$Json)
    if (-not $Json.TrimStart().StartsWith('{')) { throw 'Expected a JSON object.' }
    $options = @{}
    if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { $options.DateKind = 'String' }
    return ($Json | ConvertFrom-Json @options)
}

function Get-AntigravityProperty {
    param($Object, [string]$Name)
    if ($Object -is [PSCustomObject]) {
        $member = $Object.PSObject.Properties[$Name]
        if ($null -ne $member -and $member.Name -ceq $Name) { return ,$member.Value }
    }
    return $null
}

function Set-AntigravityProperty {
    param($Object, [string]$Name, $Value)
    $member = $Object.PSObject.Properties[$Name]
    if ($null -eq $member) { $Object | Add-Member -NotePropertyName $Name -NotePropertyValue $Value }
    elseif ($member.Name -ceq $Name) { $member.Value = $Value }
    else { throw "Antigravity config.json has an incorrectly cased $Name field." }
}

function Get-AntigravityJson {
    param([string]$Origin, [string]$Path, [string]$ApiKey)
    if ((Get-AntigravityOrigin $Origin) -cne $Origin -or -not $Origin) { throw 'Invalid CUMOB gateway.' }
    $client = New-CumobCatalogHttpClient
    $cancel = [Threading.CancellationTokenSource]::new(20000)
    $response = $null
    $stream = $null
    $memory = [IO.MemoryStream]::new()
    try {
        $client.DefaultRequestHeaders.Add('x-goog-api-key', $ApiKey)
        $client.DefaultRequestHeaders.Accept.ParseAdd('application/json')
        try {
            $response = $client.GetAsync("$Origin$Path", [Net.Http.HttpCompletionOption]::ResponseHeadersRead, $cancel.Token).GetAwaiter().GetResult()
        } catch { throw 'Gemini model discovery failed (network error or timeout).' }
        if (-not $response.IsSuccessStatusCode) {
            throw "Gemini model discovery failed (HTTP $([int]$response.StatusCode); redirects are not followed)."
        }
        $stream = $response.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
        $buffer = New-Object byte[] 8192
        do {
            try { $count = $stream.ReadAsync($buffer, 0, $buffer.Length, $cancel.Token).GetAwaiter().GetResult() }
            catch { throw 'Gemini model discovery failed (network error or timeout).' }
            if (($memory.Length + $count) -gt 1048576) { throw 'The Gemini model response exceeds 1 MiB.' }
            $memory.Write($buffer, 0, $count)
        } while ($count -gt 0)
        try { return (ConvertFrom-AntigravityJson ([Text.UTF8Encoding]::new($false, $true).GetString($memory.ToArray()))) }
        catch { throw 'The Gemini model response is not valid JSON.' }
    } finally {
        if ($null -ne $stream) { $stream.Dispose() }
        if ($null -ne $response) { $response.Dispose() }
        $memory.Dispose()
        $client.Dispose()
        $cancel.Dispose()
    }
}

function Get-AntigravityModelId {
    param($Resource)
    $name = Get-AntigravityProperty $Resource 'name'
    $methods = Get-AntigravityProperty $Resource 'supportedGenerationMethods'
    if ($name -is [string] -and $name -cmatch '^models/([A-Za-z0-9][A-Za-z0-9_.-]{0,127})\z' -and
        $methods -is [Array] -and $methods -ccontains 'generateContent') { return $Matches[1] }
    return ''
}

function Get-AntigravityDefaultModel {
    param([string]$Origin, [string]$ApiKey, [string]$Existing)
    $models = [Collections.Generic.List[string]]::new()
    $ids = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $seenTokens = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $token = ''
    for ($i = 0; $i -lt 32; $i++) {
        $path = '/v1beta/models?pageSize=1000'
        if ($token) { $path += '&pageToken=' + [Uri]::EscapeDataString($token) }
        $page = Get-AntigravityJson $Origin $path $ApiKey
        $resources = Get-AntigravityProperty $page 'models'
        if ($resources -isnot [Array]) { throw 'The Gemini model list has an invalid format.' }
        foreach ($resource in $resources) {
            $id = Get-AntigravityModelId $resource
            if ($id -and $ids.Add($id)) { $models.Add($id) }
        }
        $token = if ($null -ne $page.PSObject.Properties['nextPageToken']) {
            Get-AntigravityProperty $page 'nextPageToken'
        } else { '' }
        if ($token -isnot [string] -or $token.Length -gt 2048 -or ($token -and -not $seenTokens.Add($token))) {
            throw 'The Gemini model list returned an invalid page token.'
        }
        if (-not $token) { break }
    }
    if ($token) { throw 'The Gemini model list exceeded the pagination limit.' }
    if ($models.Count -eq 0) { throw 'No usable Gemini conversation model is available for this API Key.' }
    $selected = if ($ids.Contains($Existing)) { $Existing }
        elseif ($ids.Contains('gemini-4-argon')) { 'gemini-4-argon' }
        else { $models[0] }
    $detail = Get-AntigravityJson $Origin ("/v1beta/models/" + [Uri]::EscapeDataString($selected)) $ApiKey
    if ((Get-AntigravityModelId $detail) -cne $selected) { throw 'The selected Gemini model could not be verified.' }
    return $selected
}

function Read-AntigravityConfigBytes {
    param([string]$ConfigPath)
    $entry = Get-Item -LiteralPath $ConfigPath -Force -ErrorAction SilentlyContinue
    if ($null -ne $entry) {
        if ($entry.PSIsContainer -or ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'The Antigravity config must be a regular file, not a symlink.'
        }
        return ,[IO.File]::ReadAllBytes($ConfigPath)
    }
    return $null
}

function New-PrivateAntigravityFile {
    param([string]$Path, [byte[]]$Bytes)
    $file = [IO.File]::Open($Path, [IO.FileMode]::CreateNew)
    $file.Dispose()
    try {
        if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
            $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User
            $acl = [Security.AccessControl.FileSecurity]::new()
            $acl.SetAccessRuleProtection($true, $false)
            $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid, 'FullControl', 'Allow'))
            Set-Acl -LiteralPath $Path -AclObject $acl
        } else {
            & chmod 600 $Path
            if ($LASTEXITCODE -ne 0) { throw 'Could not protect the Antigravity config file.' }
        }
        [IO.File]::WriteAllBytes($Path, $Bytes)
    } catch {
        [IO.File]::Delete($Path)
        throw 'Could not securely write the Antigravity config file.'
    }
}

function Move-AntigravityConfig {
    param([string]$Temporary, [string]$Destination)
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
        [IO.File]::Move($Temporary, $Destination, $true)
        return
    }
    if (-not ('CumobAntigravityFile' -as [type])) {
        Add-Type -TypeDefinition @'
using System.Runtime.InteropServices;
public static class CumobAntigravityFile {
    [DllImport("kernel32.dll", EntryPoint = "MoveFileExW", ExactSpelling = true, CharSet = CharSet.Unicode)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool Move(string source, string target, int options);
}
'@
    }
    # Same-volume rename with replacement keeps the protected source ACL.
    if (-not [CumobAntigravityFile]::Move($Temporary, $Destination, 9)) {
        throw 'Could not replace Antigravity config.json. Quit Antigravity and check file permissions.'
    }
}

function Install-AntigravityGateway {
    param([string]$ConfigPath, [string]$BaseUrl, [string]$ApiKey, [switch]$Interactive, [switch]$ReplaceGateway)
    $ConfigPath = [IO.Path]::GetFullPath($ConfigPath)
    $original = Read-AntigravityConfigBytes $ConfigPath
    $utf8 = [Text.UTF8Encoding]::new($false, $true)
    $data = [PSCustomObject]@{}
    if ($null -ne $original) {
        try { $data = ConvertFrom-AntigravityJson ($utf8.GetString($original).TrimStart([char]0xFEFF)) }
        catch { throw 'Antigravity config.json is invalid JSON. Repair it before installing.' }
    }
    if ($data -isnot [PSCustomObject]) { throw 'Antigravity config.json must be a JSON object.' }
    foreach ($field in @('gateway', 'models')) {
        if ($null -eq $data.PSObject.Properties[$field]) { Set-AntigravityProperty $data $field ([PSCustomObject]@{}) }
        elseif ((Get-AntigravityProperty $data $field) -isnot [PSCustomObject]) { throw "Antigravity $field must be a JSON object." }
    }
    $previousUrl = Get-AntigravityProperty $data.gateway 'url'
    if ($null -ne $data.gateway.PSObject.Properties['url'] -and $previousUrl -isnot [string]) {
        throw 'gateway.url in Antigravity config.json must be a string.'
    }
    $previousOrigin = Get-AntigravityOrigin $previousUrl
    $origin = if ($BaseUrl) { Get-AntigravityOrigin $BaseUrl }
        elseif ($previousOrigin) { $previousOrigin }
        else { 'https://api.cumob.com' }
    if (-not $origin) { throw 'CUMOB_BASE_URL must use https://api.cumob.com or https://api.cumob.cn.' }
    if ($Interactive -and -not $BaseUrl) {
        $choice = Read-Host "CUMOB gateway: 1) https://api.cumob.com  2) https://api.cumob.cn  [Enter: $origin]"
        switch ($choice.Trim()) {
            '1' { $origin = 'https://api.cumob.com' }
            '2' { $origin = 'https://api.cumob.cn' }
            '' {}
            default { throw 'Select gateway 1 or 2, or press Enter to keep the default.' }
        }
    }
    if ($previousUrl -and -not $previousOrigin -and -not $ReplaceGateway) {
        if (-not $Interactive -or (Read-Host 'Replace the existing non-CUMOB Antigravity gateway? [y/N]') -ne 'y') {
            throw 'Existing Antigravity gateway was not replaced. Use -ReplaceAntigravityGateway to allow it.'
        }
    }
    if (-not $ApiKey -and $previousOrigin -ceq $origin) {
        $previousKey = Get-AntigravityProperty $data.gateway 'apiKey'
        if ($previousKey -is [string]) { $ApiKey = $previousKey }
    }
    if ($ApiKey -cnotmatch '^[!-~]+\z') { throw 'Provide a CUMOB API Key, or reuse a valid Key from the same CUMOB gateway.' }
    $existing = Get-AntigravityProperty $data.models 'defaultModelId'
    if ($existing -isnot [string]) { $existing = '' }
    $selected = Get-AntigravityDefaultModel $origin $ApiKey $existing
    Set-AntigravityProperty $data.gateway 'apiKey' $ApiKey
    Set-AntigravityProperty $data.gateway 'enabled' $true
    Set-AntigravityProperty $data.gateway 'url' $origin
    Set-AntigravityProperty $data.gateway 'wireProtocol' 'genai'
    Set-AntigravityProperty $data.models 'defaultModelId' $selected
    try { $bytes = $utf8.GetBytes((ConvertTo-Json -InputObject $data -Depth 100 -WarningAction Stop) + "`n") }
    catch { throw 'Antigravity settings could not be safely serialized.' }

    $equality = [Collections.StructuralComparisons]::StructuralEqualityComparer
    if (-not $equality.Equals($original, (Read-AntigravityConfigBytes $ConfigPath))) {
        throw 'Antigravity config.json changed during installation. Quit Antigravity and retry.'
    }
    $parent = [IO.Path]::GetDirectoryName($ConfigPath)
    [void][IO.Directory]::CreateDirectory($parent)
    $nonce = [Guid]::NewGuid().ToString('N')
    $backup = $null
    if ($null -ne $original) {
        $backup = Join-Path $parent "config.cumob-backup-$nonce.json"
        New-PrivateAntigravityFile $backup $original
    }
    $temporary = Join-Path $parent ".cumob-config-$nonce.tmp"
    New-PrivateAntigravityFile $temporary $bytes
    try {
        if (-not $equality.Equals($original, (Read-AntigravityConfigBytes $ConfigPath))) {
            throw 'Antigravity config.json changed during installation. Quit Antigravity and retry.'
        }
        Move-AntigravityConfig $temporary $ConfigPath
    } finally { [IO.File]::Delete($temporary) }
    Write-Host "Antigravity config: $ConfigPath"
    Write-Host "Gateway: $origin"
    Write-Host "Default Gemini model: $selected"
    if ($backup) { Write-Host "Antigravity backup: $backup" }
    Write-Host 'Restart Antigravity to load the CUMOB gateway and online Gemini models.'
}
