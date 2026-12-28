param(
    [Parameter(Mandatory = $true)]
    [string]$StateBucket,
    [string]$Terraform = 'terraform',
    [string]$TerraformDir = (Join-Path $PSScriptRoot '..\..\terraform'),
    [string]$Region = 'us-east-1'
)

$ErrorActionPreference = 'Stop'
$bucket = $StateBucket
$repositories = @{
    auth = 'auth-service'
    flag = 'flag-service'
    targeting = 'targeting-service'
    evaluation = 'evaluation-service'
    analytics = 'analytics-service'
}

$account = & aws sts get-caller-identity --query Account --output text
if ($LASTEXITCODE -ne 0 -or $account -notmatch '^\d{12}$') {
    throw 'Nao foi possivel validar a conta AWS.'
}
& aws s3api head-bucket --bucket $bucket --region $region
if ($LASTEXITCODE -ne 0) { throw 'O bucket do state nao esta acessivel; limpeza cancelada.' }
$backendFile = Join-Path $TerraformDir '.terraform\terraform.tfstate'
if (-not (Test-Path -LiteralPath $backendFile)) {
    throw 'O backend Terraform nao esta inicializado; limpeza cancelada.'
}
$backend = Get-Content -LiteralPath $backendFile -Raw | ConvertFrom-Json
if ($backend.backend.type -ne 's3' -or $backend.backend.config.bucket -ne $bucket) {
    throw 'O backend inicializado nao corresponde ao bucket esperado; limpeza cancelada.'
}

$state = @(& $Terraform "-chdir=$TerraformDir" state list)
if ($LASTEXITCODE -ne 0) { throw 'Nao foi possivel consultar o state.' }
if (@($state | Where-Object { $_ -match '(^|\.)aws_s3_bucket(\.|\[)' }).Count -gt 0) {
    throw 'Foi encontrado um bucket S3 no state; limpeza cancelada para protege-lo.'
}
if (@($state | Where-Object { $_ -match '\.aws_ecr_repository\.' }).Count -ne 5) {
    throw 'O state nao contem os cinco repositorios esperados; limpeza cancelada.'
}
$urlsJson = & $Terraform "-chdir=$TerraformDir" output -json ecr_repository_urls
if ($LASTEXITCODE -ne 0) { throw 'Nao foi possivel conferir os repositorios no state.' }
$urls = $urlsJson | ConvertFrom-Json
foreach ($key in $repositories.Keys) {
    $expected = "$account.dkr.ecr.$region.amazonaws.com/$($repositories[$key])"
    if ($urls.$key -ne $expected) {
        throw "O repositorio $($repositories[$key]) nao pertence a conta ou regiao esperada."
    }
}

Write-Output 'Bancos, dados DynamoDB, mensagens SQS e imagens ECR serao perdidos.'
Write-Output 'O bucket S3 do state nao sera apagado.'
& $Terraform "-chdir=$TerraformDir" plan -destroy '-var-file=dev.tfvars'
if ($LASTEXITCODE -ne 0) { throw 'Falha ao gerar o plano de destruicao.' }
$answer = Read-Host 'Digite APAGAR para excluir as imagens e continuar para o Terraform'
if ($answer -cne 'APAGAR') { throw 'Operacao cancelada antes de remover imagens.' }

function Get-Images([string]$Repository) {
    $json = & aws ecr describe-images --region $region --repository-name $Repository --output json
    if ($LASTEXITCODE -ne 0) { throw "Nao foi possivel consultar o ECR $Repository." }
    $result = ($json -join "`n") | ConvertFrom-Json
    return @($result.imageDetails)
}

function Remove-Image([string]$Repository, [string]$Digest) {
    if ($Digest -notmatch '^sha256:[a-f0-9]{64}$') {
        throw "Digest invalido no ECR $Repository."
    }
    $json = & aws ecr batch-delete-image --region $region --repository-name $Repository `
        --image-ids "imageDigest=$Digest" --output json
    if ($LASTEXITCODE -ne 0) { throw "Falha ao remover imagem do ECR $Repository." }
    $result = ($json -join "`n") | ConvertFrom-Json
    if ($result.failures -or -not $result.imageIds) {
        throw "O ECR $Repository nao confirmou a remocao; verifique antes de continuar."
    }
}

foreach ($repository in $repositories.Values) {
    $images = @(Get-Images $repository)
    foreach ($image in $images) {
        if ($image.imageManifestMediaType -notin @(
            'application/vnd.oci.image.index.v1+json',
            'application/vnd.docker.distribution.manifest.list.v2+json',
            'application/vnd.oci.image.manifest.v1+json',
            'application/vnd.docker.distribution.manifest.v2+json'
        )) {
            throw "Tipo de manifesto inesperado no ECR $repository; limpeza interrompida."
        }
    }
    foreach ($image in $images | Where-Object {
        $_.imageManifestMediaType -in @(
            'application/vnd.oci.image.index.v1+json',
            'application/vnd.docker.distribution.manifest.list.v2+json'
        )
    }) {
        Remove-Image $repository $image.imageDigest
    }
    $images = @(Get-Images $repository)
    foreach ($image in $images) {
        Remove-Image $repository $image.imageDigest
    }
    if (@(Get-Images $repository).Count -ne 0) {
        throw "Ainda ha imagens no ECR $repository; limpeza interrompida."
    }
    Write-Output "Imagens removidas do repositorio $repository."
}

Write-Output 'O Terraform exibira um novo plano. Digite yes apenas se concordar com a destruicao.'
& $Terraform "-chdir=$TerraformDir" destroy '-var-file=dev.tfvars'
if ($LASTEXITCODE -ne 0) { throw 'O Terraform nao concluiu a destruicao; confira o estado antes de repetir.' }

$remaining = @(& $Terraform "-chdir=$TerraformDir" state list)
if ($LASTEXITCODE -ne 0) { throw 'Nao foi possivel verificar o state apos a destruicao.' }
if ($remaining.Count -ne 0) { throw 'Ainda existem recursos no state; confira antes de encerrar.' }
& aws s3api head-bucket --bucket $bucket --region $region
if ($LASTEXITCODE -ne 0) { throw 'O bucket do state nao esta acessivel; confira no console AWS.' }
Write-Output 'State sem recursos e bucket do state acessivel.'
