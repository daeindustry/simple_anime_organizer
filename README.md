# Anime File Organizer

Automatically organize anime episode files into series-specific folders by intelligently parsing filenames.

## Overview

PowerShell script that scans a directory for anime video files and moves them into per-series folders. Detects series names from filenames matching `[Group] Series Name - Episode` patterns, including S01E01, OVA, Special, and Movie formats.

**Features:**

- Scans for `.mkv`, `.mp4`, `.avi`, `.webm` files
- 20 pattern matching strategies for robust filename detection
- Extracts season/episode from `S01E01` format
- Creates per-series folders and moves episodes
- Dry-run mode for safe testing
- Em dash sanitization for folder names

## Requirements

- Windows 10/11 or Windows Server 2016+
- PowerShell 5.1 or higher
- Read/Write permissions on the source folder
- Works on local drives and network shares

## Usage

```powershell
# Dry run (default: current directory)
.\AnimeOrganizer.ps1 -DryRun

# Specify a directory
.\AnimeOrganizer.ps1 -SourcePath "D:\Anime" -DryRun

# Execute the move
.\AnimeOrganizer.ps1 -SourcePath "D:\Anime"

# Show per-file matching details
.\AnimeOrganizer.ps1 -DryRun -ShowDetails
```

## Filename Patterns

The script tries these patterns in order:

| # | Format | Example |
|---|--------|---------|
| 1 | `[Group] Series - S01E01` / `S01E01v2` | `[Judas] Hunter x Hunter (2011) - S01E01.mkv` |
| 2 | `[Group] Series - Episode (plain)` | `[Judas] Frieren - 12.mkv` |
| 3 | Dot-separated `S01E01` | `Series.Name.S01E01.mkv` |
| 4 | `[Group] Series - OVA - Title` | `[Sub] Series - OVA - Title.mkv` |
| 5 | `[Group] Series - Special (Rip)` | `[Sub] Series - Special (DVD Rip).mkv` |
| 6 | `[Group] Movie/Special (paren)` | `[Sub] Series (Movie).mkv` |
| 7 | `Series (Year) - S01E01 - Title` | `Kaiju No. 8 (2024) - S01E01 - Title.mkv` |
| 8 | `Series (Year) - OVA - Title` | `Series (2024) - OVA - Title.mkv` |
| 9 | `Series (Year) - (Movie/Special)` | `Series (2024) - (Movie).mkv` |
| 10 | `Series - OVA - Title` (no group/year) | `Series - OVA - Title.mkv` |
| 11 | Dot-separated movie with year | `Series.2025.1080p.BluRay.mkv` |
| 12 | `[Group]Series_-_NN` (glued tag, underscore-dash) | `[Cleo]Monster_-_74_(Dual Audio_10bit_BD1080p_x265).mkv` |
| 13 | `[Group] Series S01E01` (no dash before episode) | `[YURI] Rail Wars!  S01E08 [BD 1080p x264 10bit FLAC].mkv` |
| 14 | `[Prefix][Group][Res] Series - S01 E01` | `[RUBaDUB][1080p] Call of the Night - S01 E01 [BD ...][0D6AF40C].mkv` |
| 15 | `[Prefix][Group][Res] Series - OVA N` | `[RUBaDUB][1080p] Vampire Miyu - OVA 1 [BD ...][1C98EE68].mkv` |
| 16 | `[Group] Series [NN]` (bracketed episode) | `[VCB-Commie-Funi] PERSONA5 the Animation [01][Ma10p_1080p][...].mkv` |
| 17 | `<prefix>_[Group]Series_-_NN` (junk prefix) | `Nippon Sangoku_[DB]Nippon Sangoku_-_01_(Dual Audio_10bit_BD1080p_x265).mkv` |
| 18 | Bare series with `NCED/NCOP/OP/ED` token | `Alyu Sometimes Hides Her Feelings in Russian NCED 01 BD_1080p TrueHD.mkv` |
| 19 | Bare `Series NN` (no group tag) | `Alyu Sometimes Hides Her Feelings in Russian 01.mkv` |
| 20 | `[Prefix][Group][Res] Series - text` (numberless special) | `[RUBaDUB][1080p] Call of the Night - S02 Clean Closing [BD ...][FA08FA2A].mkv` |

## Gotchas

- `.txt` sidecar files (NFO, subs, etc.) are not moved — only video files
- Unmatched files are listed at the end with no action taken
- The script prompts for confirmation before moving files (skipped in `-DryRun` mode)
- Destination file conflicts are skipped silently (not overwritten)
- `(Year)` is kept in series names (e.g., `Hunter x Hunter (2011)`)
