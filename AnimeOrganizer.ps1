[CmdletBinding()]
param(
    [ValidateScript({
        if (Test-Path -LiteralPath $_ -PathType Container) { $true }
        else { throw "Path '$_' does not exist or is not a directory." }
    })]
    [string]$SourcePath = (Get-Location).Path,
    [switch]$DryRun,
    [switch]$ShowDetails   # CHANGED: renamed from $Verbose — that name shadows PowerShell's built-in -Verbose common parameter
)

Write-Host ""
Write-Host "Enhanced Anime Organizer" -ForegroundColor Cyan
Write-Host "=========================" -ForegroundColor Cyan
Write-Host "Source: $SourcePath"
Write-Host "DryRun: $DryRun"
Write-Host ""

# Initialize counters
$movedCount      = 0
$errorCount      = 0
$foldersCreated  = 0
$skippedCount    = 0

# Get all video files
$videoFiles = Get-ChildItem -LiteralPath $SourcePath -File |
    Where-Object { $_.Extension -match '^\.(mkv|mp4|avi|webm)$' }

Write-Host "Found $($videoFiles.Count) video files" -ForegroundColor Green
Write-Host ""

if ($videoFiles.Count -eq 0) {
    Write-Host "No video files found!" -ForegroundColor Yellow
    exit
}

$seriesGroups = @{}
$unmatched = [System.Collections.Generic.List[object]]::new()

# Pre-compile regex patterns for better performance
# CHANGED: added DotSeparated flag to patterns 3 and 11 (dot-separated filenames need dots → spaces)
# CHANGED: added explicit GroupEpisode = $null to all non-episode patterns for clarity
$patterns = @(
    # Pattern 1: [Group] Series Name - S01E01 / S01E01v2
    [PSCustomObject]@{
        Regex = [regex]::new('^\[([^\]]+)\]\s+(.+?)\s+-\s+(S\d{2}E\d{2})(?:v\d+)?(?:\s|\.|$)',
                    [System.Text.RegularExpressions.RegexOptions]::Compiled)
        Type         = "Episode"
        GroupSeries  = 2
        GroupEpisode = 3
        DotSeparated = $false
    },

    # Pattern 2: [Group] Series Name - EpisodeNumber (plain digits, no S01E01)
    [PSCustomObject]@{
        Regex = [regex]::new('^\[([^\]]+)\]\s+(.+?)\s+-\s+(\d+)(?:\s|\.|$)',
                    [System.Text.RegularExpressions.RegexOptions]::Compiled)
        Type         = "Episode"
        GroupSeries  = 2
        GroupEpisode = 3
        DotSeparated = $false
    },

    # Pattern 3: Series.Name.S01E01 (dot-separated, no group tag)
    [PSCustomObject]@{
        Regex = [regex]::new('^(.+?)\.(S\d{2}E\d{2})(?:\.|$)',
                    [System.Text.RegularExpressions.RegexOptions]::Compiled)
        Type         = "Episode"
        GroupSeries  = 1
        GroupEpisode = 2
        DotSeparated = $true   # CHANGED: dots are word separators here — must convert to spaces
    },

    # Pattern 4: [Group] Series Name - OVA - Title
    [PSCustomObject]@{
        Regex = [regex]::new('^\[([^\]]+)\]\s+(.+?)\s+-\s+OVA\s+-\s+(.+?)(?:\s*\(|$)',
                    [System.Text.RegularExpressions.RegexOptions]::Compiled)
        Type         = "OVA"
        GroupSeries  = 2
        GroupEpisode = $null   # CHANGED: explicit null (OVA has no episode number)
        DotSeparated = $false
    },

    # Pattern 5: [Group] Series Name - Special Name (DVD Rip, BluRay, etc.)
    [PSCustomObject]@{
        Regex = [regex]::new('^\[([^\]]+)\]\s+(.+?)\s+-\s+(.+?)\s+\(',
                    [System.Text.RegularExpressions.RegexOptions]::Compiled)
        Type         = "Special"
        GroupSeries  = 2
        GroupEpisode = $null   # CHANGED: explicit null
        DotSeparated = $false
    },

    # Pattern 12: [Group]Series_-_NN (group glued to series, underscore-dash separator)
    #   e.g. [Cleo]Monster_-_74_(Dual Audio_10bit_BD1080p_x265).mkv
    #   Requires a literal '-' adjacent to the episode number, so it never
    #   matches the spaced ' - NN' of Pattern 2.
    [PSCustomObject]@{
        Regex = [regex]::new('^\[([^\]]+)\](.+?[^-_\s])_?-_?(\d{1,3})(?:[_\s(]|$)',
                    [System.Text.RegularExpressions.RegexOptions]::Compiled)
        Type         = "Episode"
        GroupSeries  = 2
        GroupEpisode = 3
        DotSeparated = $false
    },

    # Pattern 13: [Group] Series S01E01 (episode NOT preceded by a dash)
    #   e.g. [YURI] Rail Wars!  S01E08 [BD 1080p x264 10bit FLAC].mkv
    [PSCustomObject]@{
        Regex = [regex]::new('^\[([^\]]+)\]\s+(.+?[^-\s])\s+(S\d{2}E\d{2})(?:v\d+)?(?:\s|\.|$)',
                    [System.Text.RegularExpressions.RegexOptions]::Compiled)
        Type         = "Episode"
        GroupSeries  = 2
        GroupEpisode = 3
        DotSeparated = $false
    },

    # Pattern 14: [Prefix][Group][Res] Series - S01 E01 (season/episode separated by space,
    #   optional junk prefix before the group tag, e.g. "Oshi no Ko S01_")
    #   e.g. [RUBaDUB][1080p] Call of the Night - S01 E01 [BD x265 10bit Dual Audio AC3][0D6AF40C].mkv
    #        Oshi no Ko S01_[RUBaDUB][1080p] Oshi no Ko - S01 E01 [BD ...][373241CF].mkv
    #   Requiring two adjacent [tags] keeps it away from single-tag filenames.
    [PSCustomObject]@{
        Regex = [regex]::new('^.*?\[([^\]]+)\]\s*\[[^\]]+\]\s+(.+?[^-\s])\s+-\s+S(\d{2})\s?E(\d{2})(?:v\d+)?(?:\s|\.|$)',
                    [System.Text.RegularExpressions.RegexOptions]::Compiled)
        Type         = "Episode"
        GroupSeries  = 2
        GroupEpisode = $null   # season/episode split across groups 3+4; display only
        DotSeparated = $false
    },

    # Pattern 15: [Prefix][Group][Res] Series - OVA N (numbered OVA, no second dash)
    #   e.g. [RUBaDUB][1080p] Vampire Miyu - OVA 1 [BD x265 10bit Dual Audio AC3][1C98EE68].mkv
    [PSCustomObject]@{
        Regex = [regex]::new('^.*?\[([^\]]+)\]\s*\[[^\]]+\]\s+(.+?[^-\s])\s+-\s+OVA\s+(\d{1,3})(?:\s|\.|$)',
                    [System.Text.RegularExpressions.RegexOptions]::Compiled)
        Type         = "OVA"
        GroupSeries  = 2
        GroupEpisode = 3
        DotSeparated = $false
    },

    # Pattern 16: [Group] Series [NN] (episode number in its own brackets)
    #   e.g. [VCB-Commie-Funi] PERSONA5 the Animation [01][Ma10p_1080p][x265_flac_aac dual audio].mkv
    [PSCustomObject]@{
        Regex = [regex]::new('^\[([^\]]+)\]\s+(.+?[^-\s])\s+\[(\d{1,3})[^\]]*\]',
                    [System.Text.RegularExpressions.RegexOptions]::Compiled)
        Type         = "Episode"
        GroupSeries  = 2
        GroupEpisode = 3
        DotSeparated = $false
    },

    # Pattern 6: [Group] Movie/Special Name (no episode number, has parentheses)
    [PSCustomObject]@{
        Regex = [regex]::new('^\[([^\]]+)\]\s+(.+?)\s+\(',
                    [System.Text.RegularExpressions.RegexOptions]::Compiled)
        Type         = "Movie"
        GroupSeries  = 2
        GroupEpisode = $null   # CHANGED: explicit null
        DotSeparated = $false
    },

    # Pattern 7: Series (Year) - S01E01 - Title (no group tag)
    [PSCustomObject]@{
        Regex = [regex]::new('^(.+?\(20\d{2}\))\s+-\s+(S\d{2}E\d{2})(?:v\d+)?(?:\s|\.|$)',
                    [System.Text.RegularExpressions.RegexOptions]::Compiled)
        Type         = "Episode"
        GroupSeries  = 1
        GroupEpisode = 2
        DotSeparated = $false
    },

    # Pattern 8: Series (Year) - OVA - Title (no group tag)
    [PSCustomObject]@{
        Regex = [regex]::new('^(.+?\(20\d{2}\))\s+-\s+OVA\s+-\s+(.+?)(?:\s*\(|$)',
                    [System.Text.RegularExpressions.RegexOptions]::Compiled)
        Type         = "OVA"
        GroupSeries  = 1
        GroupEpisode = $null   # CHANGED: explicit null
        DotSeparated = $false
    },

    # Pattern 9: Series (Year) - Movie/Special (no group tag)
    [PSCustomObject]@{
        Regex = [regex]::new('^(.+?\(20\d{2}\))\s+\((?:Movie|Special)\)',
                    [System.Text.RegularExpressions.RegexOptions]::Compiled)
        Type         = "Movie"
        GroupSeries  = 1
        GroupEpisode = $null   # CHANGED: explicit null
        DotSeparated = $false
    },

    # Pattern 10: Series - OVA - Title (no group, no year)
    [PSCustomObject]@{
        Regex = [regex]::new('^(.+?)\s+-\s+OVA\s+-\s+(.+?)(?:\s*\(|$)',
                    [System.Text.RegularExpressions.RegexOptions]::Compiled)
        Type         = "OVA"
        GroupSeries  = 1
        GroupEpisode = $null   # CHANGED: explicit null
        DotSeparated = $false
    },

    # Pattern 11: Dot-separated movie with year (e.g., Name.2025.1080p...)
    [PSCustomObject]@{
        Regex = [regex]::new('^(.+?)\.(\d{4})\.\d{3,4}p',
                    [System.Text.RegularExpressions.RegexOptions]::Compiled)
        Type         = "Movie"
        GroupSeries  = 1
        GroupEpisode = $null   # CHANGED: explicit null
        DotSeparated = $true   # CHANGED: dots are word separators here — must convert to spaces
    },

    # Pattern 17: <prefix>_[Group]Series_-_NN (junk prefix before the group tag)
    #   e.g. Nippon Sangoku_[DB]Nippon Sangoku_-_01_(Dual Audio_10bit_BD1080p_x265).mkv
    #   The '^.+?\[' forces a non-empty prefix so Pattern 12 handles the no-prefix form.
    [PSCustomObject]@{
        Regex = [regex]::new('^.+?\[([^\]]+)\](.+?[^-_\s])_?-_?(\d{1,3})(?:[_\s(]|$)',
                    [System.Text.RegularExpressions.RegexOptions]::Compiled)
        Type         = "Episode"
        GroupSeries  = 2
        GroupEpisode = 3
        DotSeparated = $false
    },

    # Pattern 18: bare series with NCED/NCOP/OP/ED token (no group tag)
    #   e.g. Alyu Sometimes Hides Her Feelings in Russian NCED 01 BD_1080p TrueHD.mkv
    [PSCustomObject]@{
        Regex = [regex]::new('^(.+?[^-\s.])\s+(?:NCED|NCOP|OP|ED)\s+(\d{1,3})(?:\s|\.|$)',
                    [System.Text.RegularExpressions.RegexOptions]::Compiled)
        Type         = "Episode"
        GroupSeries  = 1
        GroupEpisode = 2
        DotSeparated = $false
    },

    # Pattern 19: bare "Series NN" (no group tag, no S01E01, number at end of name)
    #   e.g. Alyu Sometimes Hides Her Feelings in Russian 01.mkv
    #   Lowest priority in the table: series must not end in a dot, and the number
    #   is 1-3 digits not followed by more digits (excludes 4-digit years).
    [PSCustomObject]@{
        Regex = [regex]::new('^(.+?[^-\s.])\s+(\d{1,3})(?!\d)(?:\s|\.|$)',
                    [System.Text.RegularExpressions.RegexOptions]::Compiled)
        Type         = "Episode"
        GroupSeries  = 1
        GroupEpisode = 2
        DotSeparated = $false
    },

    # Pattern 20: [Prefix][Group][Res] Series - <text> (numberless special;
    #   like Pattern 5 but for double-tagged names ending in brackets, not parentheses)
    #   e.g. [RUBaDUB][1080p] Call of the Night - S02 Clean Closing [BD x265 10bit AC3][FA08FA2A].mkv
    [PSCustomObject]@{
        Regex = [regex]::new('^.*?\[([^\]]+)\]\s*\[[^\]]+\]\s+(.+?[^-\s])\s+-\s+(.+?)(?:\s*\[|$)',
                    [System.Text.RegularExpressions.RegexOptions]::Compiled)
        Type         = "Special"
        GroupSeries  = 2
        GroupEpisode = $null   # CHANGED: explicit null
        DotSeparated = $false
    }
)

Write-Host "Analyzing filenames..." -ForegroundColor Cyan
Write-Host ""

foreach ($file in $videoFiles) {
    $name    = $file.BaseName
    $matched = $false

    if ($ShowDetails) {    # CHANGED: was $Verbose
        Write-Host "Checking: $($file.Name)" -ForegroundColor Gray
    }

    foreach ($pattern in $patterns) {
        if ($pattern.Regex.IsMatch($name)) {
            $match      = $pattern.Regex.Match($name)
            $seriesName = $match.Groups[$pattern.GroupSeries].Value.Trim()

            # CHANGED: convert dots to spaces for dot-separated filename patterns
            #          Without this, Pattern 3/11 would create folders like "Attack.on.Titan"
            if ($pattern.DotSeparated) {
                $seriesName = $seriesName -replace '\.', ' '
            }

            $seriesName = $seriesName -replace '\u2013', '-'
            $seriesName = $seriesName -replace '[<>:"/\\|?*]', '_'

            # CHANGED: episode label calculation moved inside ShowDetails block —
            #          it was previously computed unconditionally but never used outside of display
            if ($ShowDetails) {    # CHANGED: was $Verbose
                $episodeLabel = ""
                if ($pattern.GroupEpisode -and $match.Groups[$pattern.GroupEpisode].Value -match '^S(\d{2})E(\d{2})(?:v\d)?$') {
                    $episodeLabel = "S$($Matches[1]) E$($Matches[2])"
                } elseif ($pattern.GroupEpisode) {
                    $episodeLabel = $match.Groups[$pattern.GroupEpisode].Value
                }

                Write-Host "  MATCHED ($($pattern.Type))!" -ForegroundColor Green
                Write-Host "  Series: $seriesName" -ForegroundColor Cyan
                if ($episodeLabel) {
                    Write-Host "  Episode/Type: $episodeLabel" -ForegroundColor Cyan
                }
            }

            # CHANGED: use List + .Add() instead of array +=
            #          array += reallocates the entire array on every append (O(n²) total)
            if (-not $seriesGroups.ContainsKey($seriesName)) {
                $seriesGroups[$seriesName] = [System.Collections.Generic.List[object]]::new()
            }
            $seriesGroups[$seriesName].Add($file)

            $matched = $true
            break
        }
    }

    if (-not $matched) {
        $unmatched.Add($file)
        if ($ShowDetails) {    # CHANGED: was $Verbose
            Write-Host "  NO MATCH" -ForegroundColor Yellow
        }
    }

    if ($ShowDetails) {    # CHANGED: was $Verbose
        Write-Host ""
    }
}

Write-Host ""
Write-Host "=========================" -ForegroundColor Cyan
Write-Host "Found $($seriesGroups.Count) series" -ForegroundColor Green
Write-Host ""

if ($seriesGroups.Count -eq 0) {
    Write-Host "No series detected!" -ForegroundColor Red

    if ($unmatched.Count -gt 0) {
        Write-Host ""
        Write-Host "Unmatched files:" -ForegroundColor Yellow
        foreach ($file in $unmatched | Select-Object -First 10) {
            Write-Host "  - $($file.Name)" -ForegroundColor Gray
        }
    }
    exit
}

# Show series summary
foreach ($series in $seriesGroups.Keys | Sort-Object) {
    Write-Host "  $series - $($seriesGroups[$series].Count) files" -ForegroundColor White
}

if ($unmatched.Count -gt 0) {
    Write-Host ""
    Write-Host "Unmatched: $($unmatched.Count) files" -ForegroundColor Yellow
}

Write-Host ""

# Confirm
if (-not $DryRun) {
    Write-Host "Ready to move files into folders." -ForegroundColor Yellow
    $response = Read-Host "Continue? (y/n)"
    if ($response -ne 'y') {
        Write-Host "Cancelled" -ForegroundColor Yellow
        exit
    }
}

Write-Host ""
Write-Host "=========================" -ForegroundColor Cyan
Write-Host "Processing files..." -ForegroundColor Cyan
Write-Host "=========================" -ForegroundColor Cyan
Write-Host ""

# Process each series
foreach ($series in $seriesGroups.Keys | Sort-Object) {
    Write-Host ""
    Write-Host "--- Series: $series ---" -ForegroundColor Cyan
    Write-Host ""

    $folderPath = Join-Path -Path $SourcePath -ChildPath $series

    if (-not (Test-Path -LiteralPath $folderPath)) {
        if ($DryRun) {
            Write-Host "[DRY RUN] Would create: $folderPath" -ForegroundColor Yellow
        } else {
            try {
                New-Item -Path $folderPath -ItemType Directory -Force | Out-Null

                if (Test-Path -LiteralPath $folderPath) {
                    Write-Host "[OK] Folder created" -ForegroundColor Green
                    $foldersCreated++
                } else {
                    Write-Host "[ERROR] Folder creation failed" -ForegroundColor Red
                    continue
                }
            } catch {
                Write-Host "[ERROR] Exception creating folder: $_" -ForegroundColor Red
                continue
            }
        }
    } else {
        Write-Host "Folder exists: $series" -ForegroundColor Gray
    }

    Write-Host ""

    foreach ($file in $seriesGroups[$series]) {
        $sourceFile = $file.FullName
        $destFile   = Join-Path -Path $folderPath -ChildPath $file.Name

        Write-Host "File: $($file.Name)" -ForegroundColor White

        if (-not (Test-Path -LiteralPath $sourceFile)) {
            Write-Host "  [ERROR] Source doesn't exist!" -ForegroundColor Red
            $errorCount++
            Write-Host ""
            continue
        }

        if (Test-Path -LiteralPath $destFile) {
            Write-Host "  [SKIPPED] Already exists in destination" -ForegroundColor Yellow
            $skippedCount++
            Write-Host ""
            continue
        }

        if ($DryRun) {
            Write-Host "  [DRY RUN] Would move to: $series\" -ForegroundColor Yellow
        } else {
            try {
                Move-Item -LiteralPath $sourceFile -Destination $destFile -ErrorAction Stop

                if (Test-Path -LiteralPath $destFile) {
                    Write-Host "  [SUCCESS] Moved!" -ForegroundColor Green
                    $movedCount++
                } else {
                    Write-Host "  [ERROR] Move reported success but file not at destination" -ForegroundColor Red
                    $errorCount++
                }
            } catch {
                Write-Host "  [ERROR] Move failed: $_" -ForegroundColor Red
                $errorCount++
            }
        }
        Write-Host ""
    }
}

# Summary
Write-Host ""
Write-Host "=========================" -ForegroundColor Cyan
Write-Host "Summary" -ForegroundColor Cyan
Write-Host "=========================" -ForegroundColor Cyan

if ($DryRun) {
    Write-Host "DRY RUN - No changes made" -ForegroundColor Yellow
} else {
    Write-Host "Folders created: $foldersCreated" -ForegroundColor White
    Write-Host "Files moved:     $movedCount"      -ForegroundColor Green
    Write-Host "Files skipped:   $skippedCount"    -ForegroundColor Yellow
    Write-Host "Errors:          $errorCount"      -ForegroundColor $(if ($errorCount -gt 0) { "Red" } else { "Green" })
}

if ($unmatched.Count -gt 0) {
    Write-Host "Unmatched files: $($unmatched.Count)" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Unmatched files list:" -ForegroundColor Yellow
    foreach ($file in $unmatched) {
        Write-Host "  - $($file.Name)" -ForegroundColor Gray
    }
}
Write-Host ""