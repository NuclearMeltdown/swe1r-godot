[CmdletBinding()]
param(
	[Parameter(Mandatory = $true)]
	[string]$SourceDir,
	[string]$FFmpeg = "ffmpeg",
	[string[]]$Clip = @(
		"Goldie", "TextCrawl", "IntroScene",
		"PlanetA", "PlanetB", "PlanetC", "PlanetD", "PlanetE", "PlanetF", "PlanetG", "PlanetJ", "PlanetTAT"
	)
)

$source = Resolve-Path -LiteralPath $SourceDir -ErrorAction Stop
$ffmpegCommand = Get-Command $FFmpeg -ErrorAction SilentlyContinue
if (-not $ffmpegCommand) {
	throw "ffmpeg was not found. Pass -FFmpeg with its full path or add it to PATH."
}
$ffmpegPath = $ffmpegCommand.Source
$destination = Join-Path $PSScriptRoot "..\game\data\videos"
New-Item -ItemType Directory -Path $destination -Force | Out-Null

foreach ($name in $Clip) {
	$input = Join-Path $source.Path "$name.avi"
	if (-not (Test-Path -LiteralPath $input -PathType Leaf)) {
		Write-Warning "Missing $name.avi; skipped."
		continue
	}
	if ((Get-Item -LiteralPath $input).Length -lt 100KB) {
		Write-Warning "$name.avi is an empty placeholder; skipped."
		continue
	}

	$videoOutput = Join-Path $destination "$name.ogv"
	$audioOutput = Join-Path $destination "$name.mp3"
	Write-Host "Converting $name.avi to Theora/Ogg ..."
	& $ffmpegPath -hide_banner -loglevel error -y -i $input -map 0:v:0 `
		-vf "scale=1280:-2:flags=lanczos,fps=24" -c:v libtheora -q:v 7 -pix_fmt yuv420p -an $videoOutput
	if ($LASTEXITCODE -ne 0) {
		throw "Video conversion failed for $name.avi (ffmpeg exit $LASTEXITCODE)."
	}

	& $ffmpegPath -hide_banner -loglevel error -y -i $input -map 0:a:0 -vn -c:a copy -f mp3 $audioOutput
	if ($LASTEXITCODE -ne 0) {
		Remove-Item -LiteralPath $audioOutput -Force -ErrorAction SilentlyContinue
		Write-Warning "Audio extraction failed for $name.avi; the movie will be silent."
	}
	Write-Host ("  video {0:N1} MB" -f ((Get-Item -LiteralPath $videoOutput).Length / 1MB))
}

Write-Host "Converted files are in $destination"
