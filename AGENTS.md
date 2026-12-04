# AnimeOrganizer

Single-file PowerShell tool (`AnimeOrganizer.ps1`). No dependencies, no build, no test suite. Windows + PowerShell 5.1+.

## Quick start

```powershell
# Dry run (default: current directory)
.\AnimeOrganizer.ps1 -DryRun

# Specify a directory + per-file matching details
.\AnimeOrganizer.ps1 -SourcePath "D:\Anime" -DryRun -ShowDetails
```

- Use `-ShowDetails`, not `-Verbose` — the switch was renamed from `$Verbose` because that name shadows PowerShell's built-in common parameter.
- Only the **top level** of the source directory is scanned (no recursion).
- Without `-DryRun` the script prompts `Continue? (y/n)` interactively — it will hang if run without a TTY; feed `y` or use `-DryRun`.

## Verifying changes

There is no test infrastructure. Check filename-matching changes with a dry run against a temp dir of sample names:

```powershell
$d = New-Item -ItemType Directory -Path (Join-Path $env:TEMP "ao-test") -Force
"[Judas] Frieren - S01E01.mkv", "Kaiju No. 8 (2024) - S01E01 - Title.mkv", "Series.Name.S01E02.mkv" |
    ForEach-Object { New-Item -ItemType File -Path (Join-Path $d $_) }
.\AnimeOrganizer.ps1 -SourcePath $d.FullName -DryRun -ShowDetails
```

## How matching works

- 20 pre-compiled regexes are tried **in order, first match wins**. The loose catch-alls — pattern 6 (`[Group] ... (paren)`) and pattern 11 (`Name.YYYY.NNNp`) — must stay after the specific patterns they overlap; insert new specific patterns **before** them. Patterns 12–20 (added for the `Y:\_Cart_Newsbin` library) target real-world formats: glued group tags (`[Cleo]Monster_-_74`), space-separated `S01 E01`, bracketed episodes (`[NN]`), junk prefixes (`Nippon Sangoku_[DB]...`), bare series with trailing numbers/NCED tokens, and numberless specials.
- Patterns 3 and 11 set `DotSeparated = $true`, which converts dots in the series name to spaces (avoids folders like `Attack.on.Titan`).
- En dash (U+2013) is normalized to `-` in folder names; `(Year)` is kept in series names (e.g. `Hunter x Hunter (2011)`).

## Gotchas

- Sidecars (`.txt`, NFO, subs) are **never moved** — only `.mkv/.mp4/.avi/.webm` are scanned; they stay in the source dir.
- Destination file conflicts are not overwritten — the file is skipped and reported as `[SKIPPED]` in output.
- Unmatched files are listed at the end with no action taken.
- Pattern details live in `README.md` (table of all 20 formats with examples).
- To verify a matching change against the full library without moving files, diff each file's resolved series between two `-DryRun -ShowDetails` runs (baseline vs. new); expect zero series changes to previously-matched files.
