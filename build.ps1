[CmdletBinding(DefaultParameterSetName = 'Unsigned')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Test')]
    [switch]$TestSign,

    [Parameter(Mandatory, ParameterSetName = 'Release')]
    [ValidatePattern('^[a-fA-F0-9]{40}$')]
    [string]$CertificateThumbprint,

    [Parameter(ParameterSetName = 'Release')]
    [string]$TimestampUrl = 'http://timestamp.digicert.com',

    [Parameter(Mandatory, ParameterSetName = 'Store')]
    [string]$StoreIdentityName,

    [Parameter(Mandatory, ParameterSetName = 'Store')]
    [string]$StorePublisher,

    [Parameter(Mandatory, ParameterSetName = 'Store')]
    [string]$StorePublisherDisplayName
)

$ErrorActionPreference = 'Stop'
$env:DOTNET_NOLOGO = '1'
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Security
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Write-Logos($layout) {
    $assets = New-Item -ItemType Directory -Path "$layout\Assets" -Force
    $sizes = @{
        StoreLogo = 50
        Square44x44Logo = 44
        Square150x150Logo = 150
        SmallTile = 71
        LargeTile = 310
        Wide310x150Logo = 150
        SplashScreen = 300
    }
    foreach ($name in $sizes.Keys) {
        $size = $sizes[$name]
        $width = if ($name -eq 'SplashScreen') { 620 } elseif ($name -eq 'Wide310x150Logo') { 310 } else { $size }
        $bitmap = [Drawing.Bitmap]::new($width, $size)
        $g = [Drawing.Graphics]::FromImage($bitmap)
        $pen = [Drawing.Pen]::new([Drawing.Color]::White, 8)
        try {
            $g.SmoothingMode = 'AntiAlias'
            $g.TranslateTransform(($width - $size) / 2, 0)
            $g.ScaleTransform($size / 100, $size / 100)
            $g.Clear([Drawing.Color]::FromArgb(37, 38, 57))
            $g.DrawLine($pen, 20, 28, 42, 50)
            $g.DrawLine($pen, 42, 50, 20, 72)
            $pen.Color = [Drawing.Color]::Turquoise
            $g.DrawLine($pen, 48, 72, 81, 72)
            $bitmap.Save("$assets\$name.png", [Drawing.Imaging.ImageFormat]::Png)
        } finally {
            $pen.Dispose()
            $g.Dispose()
            $bitmap.Dispose()
        }
    }
}

function Test-PackageSignature($file, $thumbprint) {
    # AppxSignature.p7x contains a PKCX header followed by the CMS signature.
    $archive = [IO.Compression.ZipFile]::OpenRead($file)
    try {
        $stream = $archive.GetEntry('AppxSignature.p7x').Open()
        $buffer = [IO.MemoryStream]::new()
        $stream.CopyTo($buffer)
        $bytes = $buffer.ToArray()
        if ([Text.Encoding]::ASCII.GetString($bytes, 0, 4) -ne 'PKCX') { throw 'Missing PKCX' }
        $cms = [Security.Cryptography.Pkcs.SignedCms]::new()
        $cms.Decode([byte[]]$bytes[4..($bytes.Length - 1)])
        $cms.CheckSignature($true)
        if ($cms.SignerInfos[0].Certificate.Thumbprint -ne $thumbprint) { throw 'Unexpected signer' }
    } finally {
        $archive.Dispose()
    }
}

function Invoke-TestSigning($tool, $file, $publisher) {
    $key = [Security.Cryptography.RSACng]::new(2048)
    $pfx = Join-Path ([IO.Path]::GetTempPath()) "$([guid]::NewGuid()).pfx"
    try {
        $request = [Security.Cryptography.X509Certificates.CertificateRequest]::new(
            $publisher, $key, [Security.Cryptography.HashAlgorithmName]::SHA256,
            [Security.Cryptography.RSASignaturePadding]::Pkcs1)
        $usage = [Security.Cryptography.OidCollection]::new()
        [void]$usage.Add([Security.Cryptography.Oid]::new('1.3.6.1.5.5.7.3.3'))
        $request.CertificateExtensions.Add([Security.Cryptography.X509Certificates.X509EnhancedKeyUsageExtension]::new($usage, $true))
        $request.CertificateExtensions.Add([Security.Cryptography.X509Certificates.X509KeyUsageExtension]::new('DigitalSignature', $true))
        $request.CertificateExtensions.Add([Security.Cryptography.X509Certificates.X509BasicConstraintsExtension]::new($false, $false, 0, $true))
        $now = [DateTimeOffset]::UtcNow
        $cert = $request.CreateSelfSigned($now.AddMinutes(-5), $now.AddDays(30))
        $password = [guid]::NewGuid().ToString('N')
        [IO.File]::WriteAllBytes($pfx, $cert.Export('Pfx', $password))
        & $tool sign /fd SHA256 /f $pfx /p $password $file
        if ($LASTEXITCODE) { throw 'Test signing failed' }
        Test-PackageSignature $file $cert.Thumbprint
        [IO.File]::WriteAllBytes([IO.Path]::ChangeExtension($file, '.cer'), $cert.Export('Cert'))
        Write-Host "Verified test signature ($($cert.Thumbprint)). No trust was installed."
    } finally {
        if (Test-Path $pfx) { Remove-Item -LiteralPath $pfx -Force }
        if ($cert) { $cert.Dispose() }
        $key.Dispose()
    }
}

function Write-Msix([string]$arch, [string]$output) {
    $layout = Join-Path $temp $arch
    & dotnet publish WezTermCmdPal.csproj -c Release -r "win-$arch" -o $layout -p:DebugType=None
    if ($LASTEXITCODE) { throw "Publish failed for $arch" }
    $identity.ProcessorArchitecture = $arch
    $manifest.Save("$layout\AppxManifest.xml")
    Write-Logos $layout
    & "$sdk\makeappx.exe" pack /o /d $layout /p $output | Where-Object { $_ -notmatch '^Processing "' }
    if ($LASTEXITCODE) { throw "Packaging failed for $arch" }
}

Push-Location $PSScriptRoot
$temp = Join-Path ([IO.Path]::GetTempPath()) "cmdpal-wezterm-$([guid]::NewGuid())"
try {
    & dotnet restore WezTermCmdPal.csproj
    if ($LASTEXITCODE) { throw 'Restore failed' }
    $sdk = & dotnet msbuild WezTermCmdPal.csproj -getProperty:PackagingToolPath
    if ($LASTEXITCODE) { throw 'Could not locate SDK tools' }
    $sign = "$sdk\signtool.exe"
    $manifest = [xml](Get-Content -Raw AppxManifest.xml)
    $identity = $manifest.Package.Identity
    $artifacts = New-Item -ItemType Directory -Force -Path "$PSScriptRoot\artifacts"
    $base = "$artifacts\cmdpal-wezterm-$($identity.Version)"
    if ($StoreIdentityName) {
        $identity.Name = $StoreIdentityName
        $identity.Publisher = $StorePublisher
        $manifest.Package.Properties.PublisherDisplayName = $StorePublisherDisplayName
        $packages = New-Item -ItemType Directory -Force -Path "$temp\packages"
        foreach ($arch in 'x64', 'arm64') {
            Write-Msix $arch "$packages\cmdpal-wezterm-$arch.msix"
        }
        $file = "$base-store.msixbundle"
        & "$sdk\makeappx.exe" bundle /o /bv $identity.Version /d $packages.FullName /p $file
        if ($LASTEXITCODE) { throw 'Bundling failed' }
    } else {
        if ($CertificateThumbprint) {
            $cert = Get-Item -LiteralPath "Cert:\CurrentUser\My\$CertificateThumbprint"
            $identity.Publisher = $cert.Subject
        }
        $suffix = if ($TestSign) { '-test' } elseif ($CertificateThumbprint) { '' } else { '-unsigned' }
        $file = "$base-x64$suffix.msix"
        Write-Msix 'x64' $file
    }
    if ($TestSign) {
        Invoke-TestSigning $sign $file $identity.Publisher
    } elseif ($CertificateThumbprint) {
        & $sign sign /sha1 $CertificateThumbprint /fd SHA256 /tr $TimestampUrl /td SHA256 $file
        if ($LASTEXITCODE) { throw 'Signing failed' }
        & $sign verify /pa /v $file
        if ($LASTEXITCODE) { throw 'Trust verification failed' }
    }
    Write-Host "Built $file"
} finally {
    if (Test-Path $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
    Pop-Location
}
