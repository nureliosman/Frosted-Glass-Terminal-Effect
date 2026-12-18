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

# Windows Terminal reads a setting only when its name has exactly the right capitals,
# but PowerShell ignores case when it looks up a name. These two look up names exactly.
function Get-ExactProperty($Object, [string]$Name) {
    @($Object.PSObject.Properties | Where-Object { $_.Name -ceq $Name })[0]
}

# The same name with other capitals, such as 'Opacity' for 'opacity'.
function Get-OtherCaseProperty($Object, [string]$Name) {
    @($Object.PSObject.Properties | Where-Object { $_.Name -eq $Name -and $_.Name -cne $Name })[0]
}

# A list in the glass settings would replace the user's whole list (such as all their
# color schemes), and -Undo would delete it, so lists are refused.
function Assert-NoList($Object, [string]$Path, [string]$Prefix = '') {
    foreach ($item in $Object.PSObject.Properties) {
        if ($item.Value -is [System.Management.Automation.PSCustomObject]) {
            Assert-NoList $item.Value $Path "$Prefix$($item.Name)."
        }
        elseif ($item.Value -is [array]) {
            throw "'$Prefix$($item.Name)' in '$Path' is a list. Lists are not supported, because they would replace your own entries in settings.json. Nothing was changed."
        }
    }
}

# Copies every value in $Source into $Target and returns a line for each change.
function Merge-Json($Target, $Source, [string]$Prefix = '') {
    foreach ($item in $Source.PSObject.Properties) {
        $name = $item.Name
        $existing = Get-ExactProperty $Target $name
        $otherCase = Get-OtherCaseProperty $Target $name

        if ($item.Value -is [System.Management.Automation.PSCustomObject]) {
            if ($otherCase) {
                throw "settings.json has '$Prefix$($otherCase.Name)', but Windows Terminal only reads '$Prefix$name'. Fix the capitals by hand, then run this again. The file was not changed."
            }
            if (-not $existing -or $null -eq $existing.Value) {
                $Target | Add-Member -NotePropertyName $name -NotePropertyValue ([pscustomobject]@{}) -Force
                $existing = Get-ExactProperty $Target $name
            }
            elseif ($existing.Value -is [array] -and "$Prefix$name" -ceq 'profiles') {
                # Older layout, which Windows Terminal still reads: "profiles": [ ... ].
                # Move the list to profiles.list, so there is a profiles.defaults to merge into.
                $list = $existing.Value
                $existing.Value = [pscustomobject]@{ defaults = [pscustomobject]@{}; list = $list }
                'profiles: moved the profile list to profiles.list  (the layout Windows Terminal uses now)'
            }
            elseif ($existing.Value -isnot [System.Management.Automation.PSCustomObject]) {
                throw "'$Prefix$name' has an unexpected format in settings.json, so the file was not changed."
            }
            Merge-Json $existing.Value $item.Value "$Prefix$name."
        }
        elseif ($otherCase) {
            $Target.PSObject.Properties.Remove($otherCase.Name)
            $Target | Add-Member -NotePropertyName $name -NotePropertyValue $item.Value
            "$Prefix$name = $($item.Value)  (replaces '$Prefix$($otherCase.Name)', which Windows Terminal ignores)"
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
        $otherCase = Get-OtherCaseProperty $Target $name
        if ($otherCase) {
            Write-Warning "'$Prefix$($otherCase.Name)' is kept. Windows Terminal ignores it, because it only reads '$Prefix$name'."
        }
        $existing = Get-ExactProperty $Target $name
        if (-not $existing) { continue }

        if ($item.Value -is [System.Management.Automation.PSCustomObject]) {
            # Anything else, such as the older list layout of 'profiles', holds none of these settings.
            if ($existing.Value -is [System.Management.Automation.PSCustomObject]) {
                Remove-JsonSetting $existing.Value $item.Value "$Prefix$name."
            }
        }
        else {
            "remove $Prefix$name  (was $($existing.Value))"
            $Target.PSObject.Properties.Remove($name)
        }
    }
}

# The profile list in either layout: "profiles": [ ... ] or "profiles": { "list": [ ... ] }.
function Get-ProfileList($Settings) {
    $profiles = (Get-ExactProperty $Settings 'profiles').Value
    if ($profiles -is [array]) { return $profiles }
    if ($profiles -is [System.Management.Automation.PSCustomObject]) {
        return (Get-ExactProperty $profiles 'list').Value
    }
}

# --- Find the files -----------------------------------------------------------

if (-not $GlassPath) { $GlassPath = Join-Path $PSScriptRoot 'terminal-settings.json' }
if (-not (Test-Path -LiteralPath $GlassPath)) { throw "Glass settings not found: $GlassPath" }
$GlassPath = (Resolve-Path -LiteralPath $GlassPath).ProviderPath
$glass = Read-JsonFile $GlassPath
Assert-NoList $glass $GlassPath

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

$glassDefaults = $null
$glassProfiles = (Get-ExactProperty $glass 'profiles').Value
if ($glassProfiles) { $glassDefaults = (Get-ExactProperty $glassProfiles 'defaults').Value }

# A file that can't be changed is reported, and the others are still done.
$failed = 0
foreach ($file in $files) {
    Write-Host "Windows Terminal settings: $file"
    try {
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
        if ($glassDefaults) {
            foreach ($terminalProfile in (Get-ProfileList $settings)) {
                if ($terminalProfile -isnot [System.Management.Automation.PSCustomObject]) { continue }
                $own = @($glassDefaults.PSObject.Properties | Where-Object {
                    $p = Get-ExactProperty $terminalProfile $_.Name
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
    catch {
        $failed++
        Write-Host "  $($_.Exception.Message)" -ForegroundColor Red
    }
}

# --- Windows transparency effects ---------------------------------------------

if ($Undo) {
    Write-Host 'Windows transparency effects: left as they are, because other apps use them too.'
}
elseif ($failed -eq $files.Count) {
    Write-Host 'Windows transparency effects: not changed, because no settings file could be changed.'
}
else {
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
}

if ($failed) {
    throw "$failed of $($files.Count) settings file(s) could not be changed. See the message above."
}
