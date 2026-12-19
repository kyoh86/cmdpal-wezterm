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
    foreach ($size in 44, 50, 150) {
        $bitmap = [Drawing.Bitmap]::new($size, $size)
        $g = [Drawing.Graphics]::FromImage($bitmap)
        $pen = [Drawing.Pen]::new([Drawing.Color]::White, 8)
        try {
            $g.SmoothingMode = 'AntiAlias'
            $g.ScaleTransform($size / 100, $size / 100)
            $g.Clear([Drawing.Color]::FromArgb(37, 38, 57))
            $g.DrawLine($pen, 20, 28, 42, 50)
            $g.DrawLine($pen, 42, 50, 20, 72)
            $pen.Color = [Drawing.Color]::Turquoise
            $g.DrawLine($pen, 48, 72, 81, 72)
            $bitmap.Save("$assets\Logo$size.png", [Drawing.Imaging.ImageFormat]::Png)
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

Push-Location $PSScriptRoot
$layout = Join-Path ([IO.Path]::GetTempPath()) "cmdpal-wezterm-$([guid]::NewGuid())"
try {
    & dotnet publish WezTermCmdPal.csproj -c Release -o $layout -p:DebugType=None
    if ($LASTEXITCODE) { throw 'Publish failed' }
    $sdk = & dotnet msbuild WezTermCmdPal.csproj -getProperty:PackagingToolPath
    if ($LASTEXITCODE) { throw 'Could not locate SDK tools' }
    $sign = "$sdk\signtool.exe"
    $manifest = [xml](Get-Content -Raw AppxManifest.xml)
    $identity = $manifest.Package.Identity
    if ($StoreIdentityName) {
        $identity.Name = $StoreIdentityName
        $identity.Publisher = $StorePublisher
        $manifest.Package.Properties.PublisherDisplayName = $StorePublisherDisplayName
    } elseif ($CertificateThumbprint) {
        $cert = Get-Item -LiteralPath "Cert:\CurrentUser\My\$CertificateThumbprint"
        $identity.Publisher = $cert.Subject
    }
    $manifest.Save("$layout\AppxManifest.xml")
    Write-Logos $layout
    $artifacts = New-Item -ItemType Directory -Force -Path "$PSScriptRoot\artifacts"
    $suffix = if ($TestSign) { '-test' } elseif ($StoreIdentityName) { '-store' } elseif ($CertificateThumbprint) { '' } else { '-unsigned' }
    $file = "$artifacts\cmdpal-wezterm-$($identity.Version)-x64$suffix.msix"
    & "$sdk\makeappx.exe" pack /o /d $layout /p $file | Where-Object { $_ -notmatch '^Processing "' }
    if ($LASTEXITCODE) { throw 'Packaging failed' }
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
    if (Test-Path $layout) { Remove-Item -LiteralPath $layout -Recurse -Force }
    Pop-Location
}
