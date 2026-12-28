param(
    [string]$Terraform = 'terraform',
    [string]$TerraformDir = (Join-Path $PSScriptRoot '..\..\terraform'),
    [string]$Region = 'us-east-1',
    [string]$Cluster = 'togglemaster-dev'
)

$ErrorActionPreference = 'Stop'
$namespace = 'togglemaster'

$account = (& aws sts get-caller-identity --query Account --output text)
if ($LASTEXITCODE -ne 0 -or $account -notmatch '^\d{12}$') {
    throw 'Nao foi possivel validar a conta AWS.'
}
$context = (& kubectl config current-context)
if ($LASTEXITCODE -ne 0 -or $context -ne "arn:aws:eks:${region}:${account}:cluster/$cluster") {
    throw 'O contexto Kubernetes nao corresponde ao cluster esperado na conta atual.'
}

$arnsJson = & $Terraform "-chdir=$TerraformDir" output -json database_secret_arns
if ($LASTEXITCODE -ne 0) { throw 'Nao foi possivel obter os ARNs dos bancos.' }
$arns = $arnsJson | ConvertFrom-Json
$endpointsJson = & $Terraform "-chdir=$TerraformDir" output -json database_endpoints
if ($LASTEXITCODE -ne 0) { throw 'Nao foi possivel obter os endpoints dos bancos.' }
$endpoints = $endpointsJson | ConvertFrom-Json

$existingNamespace = & kubectl get namespace $namespace --ignore-not-found -o name
if ($LASTEXITCODE -ne 0) { throw 'Nao foi possivel consultar o namespace.' }
if ($existingNamespace) {
    $existingSecrets = @(& kubectl -n $namespace get secrets -o name)
    if ($LASTEXITCODE -ne 0) { throw 'Nao foi possivel consultar os secrets existentes.' }
    foreach ($name in @('auth-secrets', 'flag-secrets', 'targeting-secrets')) {
        if ($existingSecrets -contains "secret/$name") {
            throw "O secret $name ja existe; nada sera sobrescrito."
        }
    }
}

$databases = @(
    @{ Key = 'auth'; Db = 'auth_db' },
    @{ Key = 'flag'; Db = 'flags_db' },
    @{ Key = 'targeting'; Db = 'targeting_db' }
)
$urls = @{}
foreach ($db in $databases) {
    $name = $db.Key
    $arn = $arns.$name
    $endpoint = $endpoints.$name
    if (-not $arn -or -not $arn.StartsWith("arn:aws:secretsmanager:${region}:${account}:secret:") -or -not $endpoint) {
        throw "Configuracao do banco $name ausente ou pertencente a outra conta."
    }
    $json = & aws secretsmanager get-secret-value --region $region --secret-id $arn --query SecretString --output text
    if ($LASTEXITCODE -ne 0) { throw "Nao foi possivel obter as credenciais do banco $name." }
    $credentials = ($json -join "`n") | ConvertFrom-Json
    if (-not $credentials.username -or -not $credentials.password) {
        throw "Credenciais incompletas para o banco $name."
    }
    $username = [Uri]::EscapeDataString([string]$credentials.username)
    $password = [Uri]::EscapeDataString([string]$credentials.password)
    $urls[$name] = "postgres://${username}:${password}@${endpoint}:5432/$($db.Db)?sslmode=require"
}

$bytes = New-Object byte[] 32
$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
$masterKey = [Convert]::ToBase64String($bytes)

if (-not $existingNamespace) {
    & kubectl create namespace $namespace
    if ($LASTEXITCODE -ne 0) { throw 'Nao foi possivel criar o namespace.' }
}

foreach ($db in $databases) {
    $name = $db.Key
    $data = @{
        DATABASE_URL = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($urls[$name]))
    }
    if ($name -eq 'auth') {
        $data.MASTER_KEY = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($masterKey))
    }
    $secret = @{
        apiVersion = 'v1'
        kind = 'Secret'
        metadata = @{ name = "$name-secrets"; namespace = $namespace }
        type = 'Opaque'
        data = $data
    } | ConvertTo-Json -Depth 5 -Compress
    $secret | & kubectl create -f -
    if ($LASTEXITCODE -ne 0) {
        throw "Falha ao criar $name-secrets. Verifique possivel criacao parcial antes de repetir."
    }
}
Write-Output 'Secrets dos tres bancos criados. Os valores nao foram exibidos.'
