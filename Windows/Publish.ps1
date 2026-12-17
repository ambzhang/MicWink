param(
    [string] $Model = (Join-Path $PSScriptRoot "Models/paraformer-zh-int8.onnx"),
    [ValidateSet("win-x64", "win-arm64")][string] $Runtime = "win-x64",
    [string] $Output = (Join-Path $PSScriptRoot "dist"),
    [string] $DotNet = "dotnet"
)

$ErrorActionPreference = "Stop"
if (!(Test-Path -LiteralPath $Model -PathType Leaf)) {
    throw "找不到 Paraformer 权重，请先运行 ./Prepare-Models.ps1"
}
foreach ($file in @("tokens.txt", "silero-vad.onnx")) {
    if (!(Test-Path -LiteralPath (Join-Path $PSScriptRoot "Models/$file") -PathType Leaf)) {
        throw "缺少 $file，请先运行 ./Prepare-Models.ps1"
    }
}
$expected = ((Get-Content (Join-Path $PSScriptRoot "Models/model.sha256") -Raw).Trim() -split "\s+")[0]
if ((Get-FileHash -Algorithm SHA256 -LiteralPath $Model).Hash -ne $expected) {
    throw "Paraformer 权重的 SHA-256 与项目固定版本不匹配。"
}
$staging = Join-Path ([IO.Path]::GetTempPath()) ("micwink-win-" + [guid]::NewGuid())
$folder = Join-Path $staging "速纪"
$version = ([xml](Get-Content (Join-Path $PSScriptRoot "Desktop/MicWink.Windows.csproj") -Raw)).Project.PropertyGroup.Version
$archive = Join-Path $Output "速纪-Windows-$version-$Runtime.zip"
try {
    New-Item -ItemType Directory -Path $folder,$Output -Force | Out-Null
    if (Test-Path -LiteralPath $archive) { throw "安装包已存在，请使用另一个输出目录或更新版本号。" }
    & $DotNet publish (Join-Path $PSScriptRoot "Desktop/MicWink.Windows.csproj") -c Release -r $Runtime --self-contained true -o $folder -p:DebugType=None -p:DebugSymbols=false
    if ($LASTEXITCODE -ne 0) { throw "Windows 发布构建失败。" }
    Copy-Item -LiteralPath $Model -Destination (Join-Path $folder "Models/paraformer-zh-int8.onnx")
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $folder "Models/paraformer-zh-int8.onnx")).Hash -ne $expected) {
        throw "发布目录中的模型校验失败。"
    }
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot "使用说明.txt") -Destination $folder
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot "USER_GUIDE.en.md") -Destination $folder
    [IO.Compression.ZipFile]::CreateFromDirectory($staging, $archive, [IO.Compression.CompressionLevel]::Optimal, $false)
    Write-Output $archive
}
finally {
    if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Force -Recurse }
}
