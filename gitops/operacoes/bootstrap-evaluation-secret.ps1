param(
    [string]$Region = 'us-east-1',
    [string]$Cluster = 'togglemaster-dev'
)

$ErrorActionPreference = 'Stop'
$namespace = 'togglemaster'
$baseUrl = 'http://127.0.0.1:18001'

$account = & aws sts get-caller-identity --query Account --output text
if ($LASTEXITCODE -ne 0 -or $account -notmatch '^\d{12}$') {
    throw 'Nao foi possivel validar a conta AWS.'
}
$context = & kubectl config current-context
if ($LASTEXITCODE -ne 0 -or $context -ne "arn:aws:eks:${region}:${account}:cluster/$cluster") {
    throw 'O contexto Kubernetes nao corresponde ao cluster esperado na conta atual.'
}

$existing = & kubectl -n $namespace get secret evaluation-secrets --ignore-not-found -o name
if ($LASTEXITCODE -ne 0) { throw 'Nao foi possivel consultar o secret do evaluation.' }
if ($existing) { throw 'O secret evaluation-secrets ja existe; nada sera sobrescrito.' }

$encoded = & kubectl -n $namespace get secret auth-secrets -o 'jsonpath={.data.MASTER_KEY}'
if ($LASTEXITCODE -ne 0 -or -not $encoded) { throw 'Nao foi possivel obter a chave administrativa.' }
$masterKey = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($encoded))
$health = Invoke-RestMethod -Uri "$baseUrl/health" -Method Get
if ($health.status -ne 'ok') { throw 'O auth-service nao respondeu como esperado.' }

$response = Invoke-RestMethod -Uri "$baseUrl/admin/keys" -Method Post `
    -Headers @{ Authorization = "Bearer $masterKey" } `
    -ContentType 'application/json' `
    -Body '{"name":"evaluation-service"}'
if (-not $response.key) { throw 'O auth-service nao retornou uma chave.' }

$secret = @{
    apiVersion = 'v1'
    kind = 'Secret'
    metadata = @{ name = 'evaluation-secrets'; namespace = $namespace }
    type = 'Opaque'
    data = @{
        SERVICE_API_KEY = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes([string]$response.key))
    }
} | ConvertTo-Json -Depth 5 -Compress
$secret | & kubectl create -f -
if ($LASTEXITCODE -ne 0) {
    throw 'Nao foi possivel criar evaluation-secrets; verifique antes de tentar novamente.'
}
Write-Output 'Secret do evaluation criado. A chave nao foi exibida.'
