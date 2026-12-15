<#
.SYNOPSIS
    Applies the glass effect to Windows Terminal, or removes it with -Undo.

.DESCRIPTION
    Merges terminal-settings.json into Windows Terminal's settings.json. Profiles, key
    bindings and all other settings are kept. The original file is backed up next to
    itself first. If there is nothing to change, nothing is written.

    Also turns on Windows "Transparency effects", which the frosted look needs.

    With -Undo, the settings listed in terminal-settings.json are removed instead, so
    Windows Terminal uses its own defaults for them.

    Tested in Windows PowerShell 5.1, which comes with Windows. Admin rights are not needed.

.PARAMETER Undo
    Removes the glass settings, so Windows Terminal goes back to its defaults for them.
    They are removed whatever their current value is. To get back values you had before
    using this script, restore a backup instead. Windows transparency effects are left
    as they are, because other apps use them too.

.PARAMETER SettingsPath
    The settings.json to change. By default the script finds it: the Store versions of
    Windows Terminal (stable and Preview), or the unpackaged version if neither exists.

.PARAMETER GlassPath
    The settings to apply or remove. Default: terminal-settings.json next to this script.

.EXAMPLE
    .\Apply-Terminal-Glass-Effect.ps1
    Applies the glass effect.

.EXAMPLE
    .\Apply-Terminal-Glass-Effect.ps1 -Undo
    Removes the glass effect.

.EXAMPLE
    .\Apply-Terminal-Glass-Effect.ps1 -Undo -WhatIf
    Shows what would change without changing anything. -WhatIf also works without -Undo.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [switch]$Undo,
    [string]$SettingsPath,
    [string]$GlassPath
)

$ErrorActionPreference = 'Stop'

# Windows Terminal allows comments and trailing commas in settings.json, but Windows
# PowerShell 5.1 can't read them. Quoted strings (such as URLs) are left alone.
function Remove-JsonExtras([string]$Text) {
    $string = '("(?:[^"\\]|\\.)*")'
    $Text = [regex]::Replace($Text, "$string|//[^\r\n]*|/\*[\s\S]*?\*/", '$1')
    [regex]::Replace($Text, "$string|,(?=\s*[}\]])", '$1')
}

function Read-JsonFile([string]$Path) {
    $text = Remove-JsonExtras ([IO.File]::ReadAllText($Path))
    try {
        $json = $text | ConvertFrom-Json
    }
    catch {
        throw "Could not read '$Path' as JSON, so it was not changed. Details: $($_.Exception.Message)"
    }
    if ($json -isnot [System.Management.Automation.PSCustomObject]) {
        throw "'$Path' does not contain a JSON object, so it was not changed."
    }
    $json
}

# Copies every value in $Source into $Target and returns a line for each change.
function Merge-Json($Target, $Source, [string]$Prefix = '') {
    foreach ($item in $Source.PSObject.Properties) {
        $name = $item.Name
        $existing = $Target.PSObject.Properties[$name]

        if ($item.Value -is [System.Management.Automation.PSCustomObject]) {
            if (-not $existing -or $null -eq $existing.Value) {
                $Target | Add-Member -NotePropertyName $name -NotePropertyValue ([pscustomobject]@{}) -Force
            }
            elseif ($existing.Value -isnot [System.Management.Automation.PSCustomObject]) {
                throw "'$Prefix$name' has an unexpected format in settings.json, so the file was not changed."
            }
            Merge-Json $Target.$name $item.Value "$Prefix$name."
        }
        elseif (-not $existing) {
            $Target | Add-Member -NotePropertyName $name -NotePropertyValue $item.Value
            "$Prefix$name = $($item.Value)  (was not set)"
        }
        elseif ($existing.Value -ne $item.Value) {
            "$Prefix$name = $($item.Value)  (was $($existing.Value))"
            $existing.Value = $item.Value
        }
    }
}

# Removes every setting in $Source from $Target and returns a line for each removal.
function Remove-JsonSetting($Target, $Source, [string]$Prefix = '') {
    foreach ($item in $Source.PSObject.Properties) {
        $name = $item.Name
        $existing = $Target.PSObject.Properties[$name]
        if (-not $existing) { continue }

        if ($item.Value -is [System.Management.Automation.PSCustomObject]) {
            if ($null -eq $existing.Value) { continue }
            if ($existing.Value -isnot [System.Management.Automation.PSCustomObject]) {
                throw "'$Prefix$name' has an unexpected format in settings.json, so the file was not changed."
            }
            Remove-JsonSetting $existing.Value $item.Value "$Prefix$name."
        }
        else {
            "remove $Prefix$name  (was $($existing.Value))"
            $Target.PSObject.Properties.Remove($name)
        }
    }
}

# --- Find the files -----------------------------------------------------------

if (-not $GlassPath) { $GlassPath = Join-Path $PSScriptRoot 'terminal-settings.json' }
if (-not (Test-Path -LiteralPath $GlassPath)) { throw "Glass settings not found: $GlassPath" }
$GlassPath = (Resolve-Path -LiteralPath $GlassPath).ProviderPath
$glass = Read-JsonFile $GlassPath

if ($SettingsPath) {
    if (-not (Test-Path -LiteralPath $SettingsPath)) { throw "Settings file not found: $SettingsPath" }
    $files = @((Resolve-Path -LiteralPath $SettingsPath).ProviderPath)
}
else {
    $files = @(
        "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json"
        "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState\settings.json"
    ) | Where-Object { Test-Path -LiteralPath $_ }
    if (-not $files) {
        $files = @("$env:LOCALAPPDATA\Microsoft\Windows Terminal\settings.json") |
            Where-Object { Test-Path -LiteralPath $_ }
    }
    if (-not $files) {
        throw 'No Windows Terminal settings.json found. Install Windows Terminal, open it once, then run this again.'
    }
}

# --- Windows Terminal ---------------------------------------------------------

if ($Undo) {
    $action = 'Back up and remove glass settings'
    $doneText = 'Glass effect removed.'
    $noChangeText = 'No glass settings found. Nothing to change.'
}
else {
    $action = 'Back up and apply glass settings'
    $doneText = 'Glass effect applied.'
    $noChangeText = 'Already set. Nothing to change.'
}

foreach ($file in $files) {
    Write-Host "Windows Terminal settings: $file"
    $settings = Read-JsonFile $file
    if ($Undo) { $changes = @(Remove-JsonSetting $settings $glass) }
    else { $changes = @(Merge-Json $settings $glass) }

    if ($changes.Count -eq 0) {
        Write-Host "  $noChangeText" -ForegroundColor Green
    }
    else {
        $changes | ForEach-Object { Write-Host "  $_" }

        if ($PSCmdlet.ShouldProcess($file, $action)) {
            # -Depth matters: the default of 2 would destroy the profile list.
            $newText = $settings | ConvertTo-Json -Depth 32
            $null = $newText | ConvertFrom-Json

            $oldText = [IO.File]::ReadAllText($file)
            if ((Remove-JsonExtras $oldText) -ne $oldText) {
                Write-Warning 'Comments in settings.json are not kept. They are still in the backup.'
            }
            $backup = "$file.$(Get-Date -Format 'yyyyMMdd-HHmmss-fff').glass-backup"
            Copy-Item -LiteralPath $file -Destination $backup
            [IO.File]::WriteAllText($file, $newText, (New-Object Text.UTF8Encoding $false))
            Write-Host "  $doneText" -ForegroundColor Green
            Write-Host "  Backup: $backup"
        }
    }

    # A profile's own value wins over profiles.defaults, so point those out.
    if ($glass.profiles.defaults) {
        foreach ($terminalProfile in $settings.profiles.list) {
            $own = @($glass.profiles.defaults.PSObject.Properties | Where-Object {
                $p = $terminalProfile.PSObject.Properties[$_.Name]
                $p -and ($Undo -or $p.Value -ne $_.Value)
            } | ForEach-Object { $_.Name })
            if ($own -and $Undo) {
                Write-Warning "Profile '$($terminalProfile.name)' has its own $($own -join ', '). This script didn't set that, so it is kept."
            }
            elseif ($own) {
                Write-Warning "Profile '$($terminalProfile.name)' has its own $($own -join ', '), so it will look different."
            }
        }
    }
}

# --- Windows transparency effects ---------------------------------------------

if ($Undo) {
    Write-Host 'Windows transparency effects: left as they are, because other apps use them too.'
    return
}

$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
$current = Get-ItemProperty -Path $key -Name EnableTransparency -ErrorAction SilentlyContinue
if ($current -and $current.EnableTransparency -eq 1) {
    Write-Host 'Windows transparency effects: already on.' -ForegroundColor Green
}
elseif ($PSCmdlet.ShouldProcess('Windows transparency effects', 'Turn on')) {
    if (-not (Test-Path $key)) { $null = New-Item -Path $key -Force }
    Set-ItemProperty -Path $key -Name EnableTransparency -Value 1 -Type DWord
    Write-Host 'Windows transparency effects: turned on. If you see no change, sign out and back in.' -ForegroundColor Green
}
