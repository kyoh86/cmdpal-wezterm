# Run on a clean machine without an installed copy of this extension.
param([Parameter(Mandatory)][string]$Package)

$ErrorActionPreference = 'Stop'
$project = Join-Path $PSScriptRoot '..\WezTermCmdPal.csproj'
$sdk = & dotnet msbuild $project -getProperty:PackagingToolPath
if ($LASTEXITCODE) { throw 'Could not locate SDK tools' }
$dest = Join-Path ([IO.Path]::GetTempPath()) "cmdpal-activation-$([guid]::NewGuid())"
$server = $null
try {
    & "$sdk\makeappx.exe" unpack /p (Resolve-Path $Package).Path /d $dest | Select-Object -Last 3
    if ($LASTEXITCODE) { throw 'Package extraction failed' }
    $manifest = [xml](Get-Content -Raw "$dest\AppxManifest.xml")
    $com = $manifest.SelectSingleNode("//*[local-name()='ExeServer']")
    $id = [guid]$com.Class.Id
    $server = Start-Process (Join-Path $dest $com.Executable) -ArgumentList @($com.Arguments, '-Embedding') -WorkingDirectory $dest -PassThru
    for ($attempt = 0; $attempt -lt 50; $attempt++) {
        Start-Sleep -Milliseconds 100
        if ($server.HasExited) { throw "Unexpected server exit code $($server.ExitCode)" }
        try {
            $instance = [Activator]::CreateInstance([type]::GetTypeFromCLSID($id))
            [void][Runtime.InteropServices.Marshal]::ReleaseComObject($instance)
            Write-Host "Activated COM server $id"
            return
        } catch {
            if ($attempt -eq 49) { throw }
        }
    }
} finally {
    if ($server -and !$server.HasExited) {
        $server.Kill()
        $server.WaitForExit()
    }
    if (Test-Path $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
}
