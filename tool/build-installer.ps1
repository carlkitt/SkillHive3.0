<#
.SYNOPSIS
Builds SkillHive for Windows and wraps it in an installer: dist\SkillHive-Setup-<version>.exe.
With -Apk it builds the Android app instead: dist\SkillHive-<version>.apk.
With -Publish it also sends the build to the server, and every installed SkillHive offers it.
With -Admin it builds the admin app instead: dist\SkillHive-Admin-Setup-<version>.exe.

.DESCRIPTION
The installer is how SkillHive gets onto a Windows PC the first time: run it and SkillHive is
installed for that person, with a Start menu entry and a desktop icon. It carries the whole
Release build and the Visual C++ runtime DLLs, so it also works on a PC that has never had the
Visual C++ redistributable.

With -Publish the build is sent to the SkillHive server's admin API, signed in as an admin.
The server keeps it, measures its SHA-256 and offers it from then on: the app asks for the
newest build of its kind when it opens and every hour after, shows a card in the corner of its
screen, and on Install now downloads it, checks every byte against that SHA-256 and installs
it (Windows: this installer, run silently, then SkillHive opens again; Android: the phone's own
installer, which asks the person to confirm). The server keeps the two newest builds of each
kind.

The server's addresses are private, so neither is written in this repository and this script
never prints them. Give them as -ApiUrl and -AdminUrl, or once per PC as user environment
variables (then open a new terminal):

    setx SKILLHIVE_API_URL   "<the public API address the app talks to>"
    setx SKILLHIVE_ADMIN_URL "<the admin API address, reachable over Tailscale only>"

Then, after raising version: in pubspec.yaml and writing its section in CHANGELOG.md:

    .\tool\build-installer.ps1 -Publish          # the Windows build
    .\tool\build-installer.ps1 -Apk -Publish     # the Android build

and for the admin app, which is installed by hand and never published:

    .\tool\build-installer.ps1 -Admin

Needs Inno Setup 6 for the Windows installer (https://jrsoftware.org/isinfo.php):

    winget install --id JRSoftware.InnoSetup --scope user

.PARAMETER ApiUrl
The public API address compiled into the app (API_URL), the one the app talks to. Defaults to
the SKILLHIVE_API_URL environment variable. Without it a build talks to a dev server on its
own PC, so -Publish refuses to go without it.

.PARAMETER AdminUrl
The admin API address the build is published to, or with -Admin the one compiled into the
admin app. Defaults to the SKILLHIVE_ADMIN_URL environment variable. Only with -Publish or
-Admin.

.PARAMETER Output
Where to leave the installer or APK. Defaults to dist\ beside pubspec.yaml.

.PARAMETER SkipBuild
Wrap or publish whatever was built last instead of building first. -Publish still checks that
the build carries the API address.

.PARAMETER Apk
Build the Android app rather than the Windows one, and with -Publish send that. The two are
published apart: each app asks the server for its own kind.

.PARAMETER Admin
Build the admin app (admin_app\) for Windows rather than SkillHive, and wrap it in its own
installer, which installs SkillHive Admin beside SkillHive rather than over it. The admin app
talks to the admin API only, so -AdminUrl is the address compiled into it; it is reachable
over Tailscale only, so the admin app works only on a PC on the tailnet. The admin app has no
updater: install a newer one over it by hand. Not with -Apk or -Publish.

.PARAMETER Publish
Also send the build to the server. Raise version: in pubspec.yaml first: the server takes only
a version newer than the one it has, and Android only installs an update whose build number
(the +N) has not gone down.

.PARAMETER Notes
One line about the release as a whole, shown above the list on the update card. Only with
-Publish. The list itself comes from CHANGELOG.md.

.PARAMETER Changelog
Where the changelog is. Defaults to CHANGELOG.md beside pubspec.yaml. The section for the
version being published (## 2.0.1) becomes the list of changes the app shows.

.PARAMETER Username
The admin account to publish as. Defaults to the SKILLHIVE_ADMIN_USERNAME environment
variable, and is asked for otherwise. The password is always asked for, without echo (or read
from SKILLHIVE_ADMIN_PASSWORD, for a script that runs unattended).
#>
[CmdletBinding()]
param(
    [string]$ApiUrl,
    [string]$AdminUrl,
    [string]$Output,
    [switch]$SkipBuild,
    [switch]$Apk,
    [switch]$Admin,
    [switch]$Publish,
    [string]$Notes = '',
    [string]$Changelog,
    [string]$Username
)

# ASCII only in this file: it has no byte-order mark, so Windows PowerShell reads it as ANSI,
# and a UTF-8 dash or quote decodes into characters that can end a string early.

$ErrorActionPreference = 'Stop'
$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$root = (Resolve-Path (Join-Path $scriptDir '..')).Path
# One spelling of the drive for every build from here: Flutter compares build paths
# case-sensitively, and builds that alternate between c:\ and C:\ delete each other's files.
if ($root -match '^[a-z]:') { $root = $root.Substring(0, 1).ToUpperInvariant() + $root.Substring(1) }
# The app being built: SkillHive at the root of the repository, or the admin app beside it.
if ($Admin) {
    $app = Join-Path $root 'admin_app'
    $appName = 'SkillHive Admin'
    $exeName = 'skillhive_admin.exe'
    $iss = Join-Path $app 'installer\skillhive_admin.iss'
    $setupPrefix = 'SkillHive-Admin-Setup'
} else {
    $app = $root
    $appName = 'SkillHive'
    $exeName = 'skillhive.exe'
    $iss = Join-Path $app 'installer\skillhive.iss'
    $setupPrefix = 'SkillHive-Setup'
}
if (-not $Output) { $Output = Join-Path $root 'dist' }
if (-not $ApiUrl) { $ApiUrl = $env:SKILLHIVE_API_URL }
if (-not $AdminUrl) { $AdminUrl = $env:SKILLHIVE_ADMIN_URL }
if (-not $Username) { $Username = $env:SKILLHIVE_ADMIN_USERNAME }
if ($ApiUrl) { $ApiUrl = $ApiUrl.Trim().TrimEnd('/') }
if ($AdminUrl) { $AdminUrl = $AdminUrl.Trim().TrimEnd('/') }
$platform = if ($Apk) { 'android' } else { 'windows' }

function Find-Iscc {
    $onPath = Get-Command ISCC.exe -ErrorAction SilentlyContinue
    if ($onPath) { return $onPath.Source }

    $candidates = @(
        (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'),
        (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe')
    )
    $uninstallKeys = @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Inno Setup 6_is1',
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Inno Setup 6_is1',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Inno Setup 6_is1'
    )
    foreach ($key in $uninstallKeys) {
        $location = (Get-ItemProperty $key -ErrorAction SilentlyContinue).InstallLocation
        if ($location) { $candidates += (Join-Path $location 'ISCC.exe') }
    }
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path $candidate)) { return $candidate }
    }
    throw 'Inno Setup 6 was not found. Install it with: winget install --id JRSoftware.InnoSetup --scope user'
}

function Find-VcRuntime {
    # The redistributable folder that ships with the Visual Studio C++ tools Flutter's Windows
    # build already needs. Its DLLs are the ones Microsoft licenses for copying beside an
    # application; the copies in System32 are not.
    $roots = @($env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ }
    $crtDirs = foreach ($root in $roots) {
        Get-ChildItem -Path (Join-Path $root 'Microsoft Visual Studio') -Directory -ErrorAction SilentlyContinue |
            ForEach-Object { Get-ChildItem -Path $_.FullName -Directory -ErrorAction SilentlyContinue } |
            ForEach-Object { Get-ChildItem -Path (Join-Path $_.FullName 'VC\Redist\MSVC') -Directory -ErrorAction SilentlyContinue } |
            Where-Object { $_.Name -match '^\d+(\.\d+)+$' } |
            ForEach-Object { Get-ChildItem -Path (Join-Path $_.FullName 'x64') -Directory -Filter 'Microsoft.VC14*.CRT' -ErrorAction SilentlyContinue }
    }
    $newest = $crtDirs |
        Where-Object { Test-Path (Join-Path $_.FullName 'vcruntime140.dll') } |
        Sort-Object { [version]$_.Parent.Parent.Name } -Descending |
        Select-Object -First 1
    if (-not $newest) {
        throw "No Visual C++ redistributable folder was found (Microsoft Visual Studio\*\*\VC\Redist\MSVC\<version>\x64\Microsoft.VC14x.CRT). Install Visual Studio's 'Desktop development with C++' workload, which Flutter's Windows build needs anyway."
    }
    return $newest.FullName
}

function Test-HttpUrl($url) {
    $uri = $null
    return [Uri]::TryCreate($url, [UriKind]::Absolute, [ref]$uri) -and ($uri.Scheme -eq 'http' -or $uri.Scheme -eq 'https')
}

# Whether an address works only on one network: this PC, a private range, the Android
# emulator's view of its host, or a bare machine name. An app published with one of these
# compiled in can't reach the server from anywhere else, which is every phone on mobile data.
function Test-LocalOnlyAddress($url) {
    $uri = $null
    if (-not [Uri]::TryCreate($url, [UriKind]::Absolute, [ref]$uri)) { return $false }
    # An IPv6 host comes back in its brackets, which are not part of the address.
    $h = $uri.Host.Trim('[', ']')
    if ($h -eq 'localhost') { return $true }
    switch ($uri.HostNameType) {
        ([UriHostNameType]::IPv4) { return [bool]($h -match '^(10\.|127\.|192\.168\.|169\.254\.|172\.(1[6-9]|2\d|3[01])\.)') }
        ([UriHostNameType]::IPv6) {
            $ip = $null
            if (-not [Net.IPAddress]::TryParse($h, [ref]$ip)) { return $false }
            # Loopback, link-local, site-local, or a unique local address (fc00::/7).
            return [Net.IPAddress]::IsLoopback($ip) -or $ip.IsIPv6LinkLocal -or $ip.IsIPv6SiteLocal -or (($ip.GetAddressBytes()[0] -band 0xfe) -eq 0xfc)
        }
        default { return [bool]($h -notmatch '\.') }
    }
}

# Whether the build at $path has $address compiled into it. What the app will talk to is
# inside the build, not on this command line: -SkipBuild wraps whatever was built last,
# however that was built. The Dart compiler keeps API_URL as plain text in the app's
# snapshot, which is libapp.so inside an APK and data\app.so beside the Windows exe.
function Test-BuildCarriesAddress($path, $address) {
    if ($path -like '*.apk') {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = [IO.Compression.ZipFile]::OpenRead($path)
        try {
            $entry = $zip.Entries | Where-Object { $_.FullName -like 'lib/*/libapp.so' } | Select-Object -First 1
            if (-not $entry) { throw "There is no libapp.so in $path, so it isn't a release build of the app." }
            $memory = New-Object IO.MemoryStream
            $stream = $entry.Open()
            try { $stream.CopyTo($memory) } finally { $stream.Dispose() }
            $bytes = $memory.ToArray()
        } finally { $zip.Dispose() }
    } else {
        if (-not (Test-Path $path)) { throw "There is no $path, so it isn't a release build of the app." }
        $bytes = [IO.File]::ReadAllBytes($path)
    }
    return [Text.Encoding]::ASCII.GetString($bytes).Contains($address)
}

# What CHANGELOG.md says, in the words the update card's banners use.
$kindWords = @{
    'new' = 'feature'; 'feature' = 'feature'; 'new feature' = 'feature'; 'added' = 'feature'
    'changed' = 'change'; 'change' = 'change'; 'modified' = 'change'
    'fixed' = 'fix'; 'fix' = 'fix'
    'removed' = 'removal'; 'removal' = 'removal'; 'remove' = 'removal'
}

<#
Reads the `## <version>` section of CHANGELOG.md into the shape the server takes, as JSON
text: one entry per line, each with its banner, where in the app it lands, and what it says.

Refuses a line it can't read rather than dropping it: an update card showing half the list
as though it were the whole of what changed is worse than a publish that stops here.
#>
function Read-Changelog($path, $forVersion) {
    if (-not (Test-Path $path)) {
        Write-Warning "No changelog at $path, so this one publishes with -Notes alone."
        return $null
    }

    $lines = Get-Content $path -Encoding UTF8
    $inSection = $false
    $entries = @()
    $lineNumber = 0

    # The server's own limits (publishSchema in backend\src\modules\updates\updates.service.ts),
    # checked here so a line that is too long stops the publish before the build goes up.
    $maxArea = 40
    $maxSummary = 240
    $maxEntries = 40

    foreach ($line in $lines) {
        $lineNumber += 1

        if ($line -match '^##\s+(.+?)\s*$') {
            # The next version's heading ends this one's section.
            if ($inSection) { break }
            if ($Matches[1].Trim() -eq $forVersion) { $inSection = $true }
            continue
        }
        if (-not $inSection) { continue }
        if ($line -notmatch '^\s*-\s+(.*\S)\s*$') { continue }

        $parts = $Matches[1] -split '\|'
        if ($parts.Count -lt 3) {
            throw "CHANGELOG.md line ${lineNumber}: needs three parts separated by | -- kind | where | what changed."
        }

        $kindWord = $parts[0].Trim().ToLowerInvariant()
        if (-not $kindWords.ContainsKey($kindWord)) {
            throw "CHANGELOG.md line ${lineNumber}: '$kindWord' is not a kind. Use one of: $(($kindWords.Keys | Sort-Object) -join ', ')."
        }

        $where = $parts[1].Trim()
        if ($where -eq '-' -or $where -eq '') { $where = $null }
        elseif ($where.Length -gt $maxArea) {
            throw "CHANGELOG.md line ${lineNumber}: '$where' is longer than $maxArea characters. Name the screen, not the steps to it."
        }

        # Anything after the third | is part of the sentence, not a fourth field.
        $summary = ($parts[2..($parts.Count - 1)] -join '|').Trim()
        if (-not $summary) { throw "CHANGELOG.md line ${lineNumber}: needs a sentence saying what changed." }
        if ($summary.Length -gt $maxSummary) {
            throw "CHANGELOG.md line ${lineNumber}: the sentence is $($summary.Length) characters and the card holds $maxSummary. Say it shorter, or split it into two lines."
        }

        $entries += [ordered]@{ kind = $kindWords[$kindWord]; area = $where; summary = $summary }
    }

    if (-not $inSection) {
        Write-Warning "CHANGELOG.md has no '## $forVersion' section, so this one publishes with -Notes alone."
        return $null
    }
    if ($entries.Count -eq 0) {
        Write-Warning "CHANGELOG.md's '## $forVersion' section lists nothing, so this one publishes with -Notes alone."
        return $null
    }
    if ($entries.Count -gt $maxEntries) {
        throw "CHANGELOG.md's '## $forVersion' section lists $($entries.Count) changes and the server takes $maxEntries. Fold the small ones together."
    }

    # Built one entry at a time and joined: ConvertTo-Json on a one-item array hands back the
    # item rather than a list of one in Windows PowerShell.
    $json = '[' + (($entries | ForEach-Object { $_ | ConvertTo-Json -Compress -Depth 4 }) -join ',') + ']'
    return [pscustomobject]@{ Entries = $entries; Json = $json }
}

# The server's own sentence for a refusal ({ "error": { "code", "message" } }), when it sent one.
function Read-ApiError($errorRecord) {
    $body = $errorRecord.ErrorDetails.Message
    if ($body) {
        try {
            $parsed = $body | ConvertFrom-Json
            if ($parsed.error.message) { return $parsed.error.message }
        } catch {}
        return $body
    }
    return $errorRecord.Exception.Message
}

# Runs flutter or ISCC and returns its exit code, which is what says whether it worked.
# Windows PowerShell turns each line a program writes to stderr into an error record when that
# stream is redirected (or in the ISE), and under 'Stop' the first one would end this script:
# Gradle's Java warnings are written there on every Android build.
function Invoke-Tool([string]$exe, [string[]]$arguments) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & $exe @arguments | Out-Host
        return $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
    }
}

# The admin API, as JSON. $path starts at /api/v1.
function Invoke-AdminApi($method, $path, $body, $token) {
    $request = @{ Method = $method; Uri = "$AdminUrl/api/v1$path"; ContentType = 'application/json' }
    if ($null -ne $body) { $request.Body = [Text.Encoding]::UTF8.GetBytes(($body | ConvertTo-Json -Compress)) }
    if ($token) { $request.Headers = @{ Authorization = "Bearer $token" } }
    return Invoke-RestMethod @request
}

# Like compareVersions in backend\src\modules\updates\updates.service.ts: the three numbers,
# then the build number, which counts only when both sides have one.
function Compare-AppVersion($a, $b) {
    $pa = @($a.version.Split('.') | ForEach-Object { [int]$_ })
    $pb = @($b.version.Split('.') | ForEach-Object { [int]$_ })
    for ($i = 0; $i -lt 3; $i++) {
        if ($pa[$i] -ne $pb[$i]) { return $pa[$i] - $pb[$i] }
    }
    if ($null -eq $a.build -or $null -eq $b.build) { return 0 }
    return [int]$a.build - [int]$b.build
}

function Format-AppVersion($v) {
    if ($null -eq $v.build) { return $v.version }
    return "$($v.version)+$($v.build)"
}

# pubspec.yaml's `version: 2.0.0+1`: the three numbers name the file, and both halves are
# published so the app can tell a rebuild of its own version from itself.
$pubspec = Get-Content (Join-Path $app 'pubspec.yaml') -Raw
if ($pubspec -notmatch '(?m)^version:\s*(\d+\.\d+\.\d+)(?:\+(\d+))?') { throw 'No version: line found in pubspec.yaml' }
$version = $Matches[1]
$build = if ($Matches[2]) { [int]$Matches[2] } else { $null }
$thisBuild = [pscustomobject]@{ version = $version; build = $build }

# Everything that can stop a publish is checked before the build, which takes minutes.
if ($Admin) {
    if ($Apk) { throw 'The admin app is for Windows only, so -Admin does not go with -Apk.' }
    if ($Publish) { throw 'The admin app has no updater, so -Admin does not go with -Publish: install a newer one over it by hand.' }
    if ($PSBoundParameters.ContainsKey('ApiUrl')) {
        throw '-ApiUrl is the address SkillHive talks to. The admin app talks to the admin API only: give that as -AdminUrl.'
    }
    if ($AdminUrl -and -not (Test-HttpUrl $AdminUrl)) { throw 'The admin address (-AdminUrl or SKILLHIVE_ADMIN_URL) is not an http:// or https:// address.' }
    # From here on, the address compiled into the build is the admin API's.
    $ApiUrl = $AdminUrl
}
if ($ApiUrl -and -not (Test-HttpUrl $ApiUrl)) { throw 'The API address (-ApiUrl or SKILLHIVE_API_URL) is not an http:// or https:// address.' }
if ($Publish) {
    if (-not $ApiUrl) {
        throw 'Publishing needs the public API address the app talks to: give -ApiUrl, or set SKILLHIVE_API_URL (see Get-Help .\tool\build-installer.ps1). Without it the build talks to a dev server on its own PC.'
    }
    if (Test-LocalOnlyAddress $ApiUrl) {
        throw 'The API address (-ApiUrl or SKILLHIVE_API_URL) works only on one PC or one network, so an app published with it compiled in could not reach the server from anywhere else. Use the public address.'
    }
    if (-not $AdminUrl) { throw 'Publishing needs the admin API address: give -AdminUrl, or set SKILLHIVE_ADMIN_URL.' }
    if (-not (Test-HttpUrl $AdminUrl)) { throw 'The admin address (-AdminUrl or SKILLHIVE_ADMIN_URL) is not an http:// or https:// address.' }
} elseif (-not $Admin -and $AdminUrl -and $PSBoundParameters.ContainsKey('AdminUrl')) {
    throw '-AdminUrl says where to publish, so it only means something with -Publish or -Admin.'
}

if ($Apk) {
    $gradle = Get-Content (Join-Path $app 'android\app\build.gradle.kts') -Raw
    if ($gradle -match 'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)') {
        Write-Warning ("The APK is signed with this PC's debug key. A phone installs an update only when it is signed " +
            'with the same key as the SkillHive already on it, so every APK must be built on this PC; a release ' +
            'key in android\app\build.gradle.kts, set up before the first install, lifts that.')
    }
}

Push-Location $app
$session = $null
try {
    if (-not (Test-Path $Output)) { New-Item -ItemType Directory -Path $Output | Out-Null }
    $Output = (Resolve-Path $Output).Path

    if ($Publish) {
        # Read before anything is built or sent, and shown back: a mistyped changelog stops the
        # publish here, and whoever publishes sees what everyone is about to be told.
        if (-not $Changelog) { $Changelog = Join-Path $app 'CHANGELOG.md' }
        # Not $changelog: variable names are case-insensitive here, so that would overwrite the
        # -Changelog parameter with its own result.
        $changeList = Read-Changelog $Changelog $version
        if ($changeList) {
            # ${version} rather than $version: a colon straight after a name reads as a scope
            # qualifier, like $env:PATH.
            Write-Host "What the app will show for ${version}:"
            $banners = @{ feature = 'NEW'; change = 'CHANGED'; fix = 'FIXED'; removal = 'REMOVED' }
            foreach ($entry in $changeList.Entries) {
                $where = if ($entry.area) { $entry.area } else { 'the whole app' }
                Write-Host ("  [{0}] {1}  ({2})" -f $banners[$entry.kind], $entry.summary, $where)
            }
        }

        if (-not $Username) { $Username = Read-Host 'Admin username' }
        $password = $env:SKILLHIVE_ADMIN_PASSWORD
        if (-not $password) {
            $secure = Read-Host 'Password' -AsSecureString
            $password = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure))
        }

        # Windows PowerShell 5.1 does not reach for TLS 1.2 on its own on every PC.
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

        # Signed in now, so a wrong password or an account that can't publish stops this before
        # the build rather than after it.
        Write-Host "Signing in to the admin API as $Username..."
        try {
            $session = Invoke-AdminApi 'Post' '/auth/login' @{ username = $Username; password = $password }
        } catch {
            # No answer at all is the admin API out of reach, not a wrong password.
            $hint = if ($_.ErrorDetails.Message) { '' } else { ' (Is this PC on the tailnet, and is the admin API served there?)' }
            throw "Could not sign in as ${Username}: $(Read-ApiError $_)$hint"
        }
        $password = $null
        if (@($session.user.roles) -notcontains 'admin') { throw "Publishing is for admins, and $Username is not one." }

        # The newest build already published for this platform: the server refuses anything not
        # newer, and Android refuses an update whose build number went down.
        try {
            $published = @((Invoke-AdminApi 'Get' '/admin/updates' $null $session.accessToken).releases) |
                Where-Object { $_.platform -eq $platform } | Select-Object -First 1
        } catch {
            throw "Could not ask the server what it has: $(Read-ApiError $_)"
        }
        if ($published) {
            if ((Compare-AppVersion $thisBuild $published) -le 0) {
                throw "$(Format-AppVersion $thisBuild) is not newer than $(Format-AppVersion $published), the $platform build already published. Raise version: in pubspec.yaml and run this again."
            }
            if ($Apk -and $null -ne $published.build -and ($null -eq $build -or $build -lt [int]$published.build)) {
                throw "Android won't install $(Format-AppVersion $thisBuild) over $(Format-AppVersion $published): its build number (the +N in pubspec.yaml) went down. Raise it to at least $($published.build)."
            }
        }
    }

    if (-not $ApiUrl) {
        $which = if ($Admin) { 'admin address (-AdminUrl or SKILLHIVE_ADMIN_URL)' } else { 'API address (-ApiUrl or SKILLHIVE_API_URL)' }
        Write-Warning "No ${which}: this build talks to a dev server on the PC it runs on. Fine for trying the installer, not for anyone else."
    }

    if (-not $SkipBuild) {
        # Harmless, and it stops a build from deleting files an earlier build from a
        # differently spelt path (c:\ or C:\) has just unpacked; see Flutter's
        # trackSharedBuildDirectory.
        Remove-Item -LiteralPath (Join-Path $app 'build\.last_build_id') -ErrorAction SilentlyContinue
    }

    if ($Apk) {
        # Android installs an APK itself, so there is nothing to wrap it in and no runtime to
        # carry: the file flutter leaves behind is the whole of it.
        if (-not $SkipBuild) {
            $buildArgs = @('build', 'apk', '--release')
            if ($ApiUrl) { $buildArgs += "--dart-define=API_URL=$ApiUrl" }
            Write-Host 'Building SkillHive for Android...'
            $code = Invoke-Tool 'flutter' $buildArgs
            if ($code -ne 0) { throw "flutter build apk failed with exit code $code" }
        }

        $built = Join-Path $app 'build\app\outputs\flutter-apk\app-release.apk'
        if (-not (Test-Path $built)) { throw "No APK at $built" }
        $binary = $built
        # Named for its version: the app saves an update under the name it was published as.
        $setup = Join-Path $Output "SkillHive-$version.apk"
        Copy-Item -LiteralPath $built -Destination $setup -Force
        Write-Host "APK: $setup"
    } else {
        $release = Join-Path $app 'build\windows\x64\runner\Release'
        if (-not $SkipBuild) {
            $buildArgs = @('build', 'windows', '--release')
            if ($ApiUrl) { $buildArgs += "--dart-define=API_URL=$ApiUrl" }
            Write-Host "Building $appName for Windows..."
            $code = Invoke-Tool 'flutter' $buildArgs
            if ($code -ne 0) { throw "flutter build windows failed with exit code $code" }
        }
        if (-not (Test-Path (Join-Path $release $exeName))) { throw "No build output at $release" }
        $binary = Join-Path $release 'data\app.so'

        $iscc = Find-Iscc
        $crt = Find-VcRuntime
        Write-Host "Wrapping $release"
        Write-Host "  with the Visual C++ runtime from $crt"
        $code = Invoke-Tool $iscc @('/Qp', "/DReleaseDir=$release", "/DCrtDir=$crt", "/DAppVersion=$version", "/DOutputDir=$Output", $iss)
        if ($code -ne 0) { throw "Inno Setup compile failed with exit code $code" }

        $setup = Join-Path $Output "$setupPrefix-$version.exe"
        if (-not (Test-Path $setup)) { throw "Inno Setup finished but $setup is not there" }
        Write-Host "Installer: $setup"
    }

    if ($Admin) {
        Write-Host 'Open that file on an admin''s PC to install SkillHive Admin. It reaches the admin API only from a PC on the tailnet.'
        return
    }
    if (-not $Publish) {
        $where = if ($Apk) { 'phone' } else { 'PC' }
        Write-Host "Open that file on the $where to install SkillHive, or run this again with -Publish so installed apps fetch it themselves."
        return
    }

    # Checked against the build itself, not this command line: see Test-BuildCarriesAddress.
    if (-not (Test-BuildCarriesAddress $binary $ApiUrl)) {
        throw 'That build does not carry the API address given here, so it was built against some other server. Build again (without -SkipBuild), then publish that.'
    }

    # The access token lasts minutes and the build took longer, so the session is renewed for
    # the upload (renewing also replaces the refresh token).
    try {
        $renewed = Invoke-AdminApi 'Post' '/auth/refresh' @{ refreshToken = $session.refreshToken }
        $session.accessToken = $renewed.accessToken
        $session.refreshToken = $renewed.refreshToken
    } catch {
        throw "The admin session couldn't be renewed after the build: $(Read-ApiError $_) Run this again with -SkipBuild to publish what was just built."
    }

    $file = Split-Path $setup -Leaf
    Write-Host "Publishing $file ($([math]::Round((Get-Item $setup).Length / 1MB, 1)) MB)..."
    Add-Type -AssemblyName System.Net.Http
    $client = New-Object System.Net.Http.HttpClient
    $client.Timeout = [TimeSpan]::FromMinutes(15)
    $client.DefaultRequestHeaders.Add('Authorization', "Bearer $($session.accessToken)")
    $stream = [IO.File]::OpenRead($setup)
    try {
        $form = New-Object System.Net.Http.MultipartFormDataContent
        # The text fields first, then the file.
        $form.Add((New-Object System.Net.Http.StringContent($platform)), 'platform')
        $form.Add((New-Object System.Net.Http.StringContent($version)), 'version')
        if ($null -ne $build) { $form.Add((New-Object System.Net.Http.StringContent([string]$build)), 'build') }
        $form.Add((New-Object System.Net.Http.StringContent($Notes, [Text.Encoding]::UTF8)), 'notes')
        if ($changeList) {
            # UTF-8 explicitly: a StringContent left to its default would send accented words as
            # bytes the server reads back as something else.
            $form.Add((New-Object System.Net.Http.StringContent($changeList.Json, [Text.Encoding]::UTF8, 'application/json')), 'changes')
        }
        $content = New-Object System.Net.Http.StreamContent($stream)
        $content.Headers.ContentType = [System.Net.Http.Headers.MediaTypeHeaderValue]::Parse('application/octet-stream')
        $form.Add($content, 'file', $file)

        $response = $client.PostAsync("$AdminUrl/api/v1/admin/updates", $form).GetAwaiter().GetResult()
        $body = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
    } finally {
        $stream.Dispose()
        $client.Dispose()
    }
    if (-not $response.IsSuccessStatusCode) {
        $reason = try { ($body | ConvertFrom-Json).error.message } catch { $body }
        throw "The server refused the build ($([int]$response.StatusCode)): $reason"
    }

    $published = ($body | ConvertFrom-Json).release
    Write-Host "Published: $($published.file) as the $($published.platform) build, version $(Format-AppVersion $published)"
    Write-Host "  sha256 $($published.sha256)"
    if ($published.changes) { Write-Host "  $(@($published.changes).Count) changes listed on the update card" }
    Write-Host "Every $($published.platform) SkillHive asks the server about this when it opens and every hour after."
}
finally {
    if ($session -and $session.refreshToken) {
        try { Invoke-AdminApi 'Post' '/auth/logout' @{ refreshToken = $session.refreshToken } | Out-Null } catch {}
    }
    Pop-Location
}
