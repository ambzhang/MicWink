# Hydrate the ignored model directory from a local cache or verified upstream files.
[CmdletBinding()]
param(
    [string] $Source,
    [switch] $Offline
)
$ErrorActionPreference = 'Stop'
$dest = Join-Path $PSScriptRoot 'Models'
$base = 'https://huggingface.co/csukuangfj/sherpa-onnx-paraformer-zh-2023-09-14/resolve/def027084691107096b5ebba69785756d63de6c5'
$items = @(
    @{ Name = 'paraformer-zh-int8.onnx'; Url = "$base/model.int8.onnx"
       Hash = ((Get-Content (Join-Path $dest 'model.sha256') -Raw).Trim() -split '\s+')[0] }
    @{ Name = 'tokens.txt'; Url = "$base/tokens.txt"
       Hash = '59aba8873a2ed1e122c25fee421e25f283b63290efbde85c1f01a853d83cb6e6' }
    @{ Name = 'silero-vad.onnx'; Url = 'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/silero_vad.onnx'
       Hash = '9e2449e1087496d8d4caba907f23e0bd3f78d91fa552479bb9c23ac09cbb1fd6' }
)
foreach ($item in $items) {
    $name = $item.Name
    $file = Join-Path $dest $name
    if (Test-Path -LiteralPath $file) {
        if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $item.Hash) {
            throw "SHA-256 mismatch. Move the existing $name aside and retry."
        }
        Write-Host "Verified $name"
        continue
    }
    $temp = Join-Path $dest ("." + [guid]::NewGuid() + '.part')
    try {
        $local = if ($Source) { Join-Path $Source $name }
        if ($Source -and $name -eq 'paraformer-zh-int8.onnx' -and !(Test-Path -LiteralPath $local)) {
            $local = Join-Path $Source 'model.int8.onnx'
        }
        if ($local -and (Test-Path -LiteralPath $local -PathType Leaf)) {
            Copy-Item -LiteralPath $local -Destination $temp
        } elseif ($Offline) {
            throw "Offline model asset missing: $name"
        } else {
            Write-Host "Downloading $name"
            Invoke-WebRequest -Uri $item.Url -OutFile $temp -UseBasicParsing
        }
        if ((Get-FileHash -LiteralPath $temp -Algorithm SHA256).Hash -ne $item.Hash) {
            throw "SHA-256 mismatch for $name"
        }
        Move-Item -LiteralPath $temp -Destination $file
        Write-Host "Verified $name"
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp }
    }
}
