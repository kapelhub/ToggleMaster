param(
    [string]$Region = 'us-east-1',
    [string]$Cluster = 'togglemaster-dev'
)

$ErrorActionPreference = 'Stop'
$namespace = 'togglemaster'
$forwards = @()

function Start-Forward([string]$Service, [int]$TargetPort) {
    $start = New-Object System.Diagnostics.ProcessStartInfo
    $start.FileName = (Get-Command kubectl -CommandType Application).Source
    $start.Arguments = "-n $namespace port-forward service/$Service :$TargetPort --address 127.0.0.1"
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.CreateNoWindow = $true
    $process = [System.Diagnostics.Process]::Start($start)
    if (-not $process) { throw "Nao foi possivel iniciar port-forward de $Service." }
    $script:forwards += $process
    $lineTask = $process.StandardOutput.ReadLineAsync()
    if (-not $lineTask.Wait(30000)) { throw "Tempo esgotado ao encaminhar $Service." }
    $line = $lineTask.Result
    if ($line -notmatch '^Forwarding from 127\.0\.0\.1:(\d+) -> \d+$') {
        throw "Port-forward de $Service nao ficou disponivel."
    }
    return [int]$Matches[1]
}

try {
    $account = & aws sts get-caller-identity --query Account --output text
    if ($LASTEXITCODE -ne 0 -or $account -notmatch '^\d{12}$') {
        throw 'Nao foi possivel validar a conta AWS.'
    }
    $context = & kubectl config current-context
    if ($LASTEXITCODE -ne 0 -or $context -ne "arn:aws:eks:${region}:${account}:cluster/$Cluster") {
        throw 'O contexto Kubernetes nao corresponde ao cluster esperado.'
    }
    $encoded = & kubectl -n $namespace get secret evaluation-secrets -o 'jsonpath={.data.SERVICE_API_KEY}'
    if ($LASTEXITCODE -ne 0 -or -not $encoded) { throw 'Secret de evaluation indisponivel.' }
    $apiKey = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($encoded))
    $headers = @{ Authorization = "Bearer $apiKey" }

    $flagPort = Start-Forward 'flag-service' 8002
    $rulePort = Start-Forward 'targeting-service' 8003
    $evaluationPort = Start-Forward 'evaluation-service' 8004
    $flagName = 'teste-fase3-' + [guid]::NewGuid().ToString('N').Substring(0, 12)
    $userId = 'usuario-teste-fase3'

    $flagBody = @{ name = $flagName; description = 'Teste da fase 3'; is_enabled = $true } |
        ConvertTo-Json -Compress
    $flag = Invoke-RestMethod -Method Post -Uri "http://127.0.0.1:$flagPort/flags" `
        -Headers $headers -ContentType 'application/json' -Body $flagBody
    if ($flag.name -ne $flagName -or $flag.is_enabled -ne $true) {
        throw 'A flag criada nao corresponde ao solicitado.'
    }
    Write-Output 'Flag criada com sucesso.'

    $ruleBody = @{ flag_name = $flagName; is_enabled = $true; rules = @{ type = 'PERCENTAGE'; value = 100 } } |
        ConvertTo-Json -Depth 4 -Compress
    $rule = Invoke-RestMethod -Method Post -Uri "http://127.0.0.1:$rulePort/rules" `
        -Headers $headers -ContentType 'application/json' -Body $ruleBody
    if ($rule.flag_name -ne $flagName -or $rule.is_enabled -ne $true) {
        throw 'A regra criada nao corresponde ao solicitado.'
    }
    Write-Output 'Regra de segmentacao criada com sucesso.'

    for ($i = 1; $i -le 2; $i++) {
        $result = Invoke-RestMethod -Method Get `
            -Uri "http://127.0.0.1:$evaluationPort/evaluate?user_id=$userId&flag_name=$flagName"
        if ($result.flag_name -ne $flagName -or $result.user_id -ne $userId -or $result.result -ne $true) {
            throw "Resultado inesperado na avaliacao $i."
        }
    }
    Write-Output 'Duas avaliacoes retornaram o resultado esperado.'

    Start-Sleep -Seconds 2
    $evaluationLogs = & kubectl -n $namespace logs deployment/evaluation-service --tail=100
    if ($LASTEXITCODE -ne 0) { throw 'Nao foi possivel consultar os logs de avaliacao.' }
    $logText = $evaluationLogs -join "`n"
    if (-not $logText.Contains("Cache MISS para flag '$flagName'") -or
        -not $logText.Contains("Cache HIT para flag '$flagName'")) {
        throw 'Nao foi possivel confirmar cache MISS e HIT nos logs.'
    }
    Write-Output 'Cache Redis confirmado: MISS seguido de HIT.'

    $query = "Items[?flag_name.S=='$flagName' && user_id.S=='$userId'].event_id.S"
    $deadline = (Get-Date).AddSeconds(90)
    $found = $false
    do {
        $items = & aws dynamodb scan --region $region --table-name ToggleMasterAnalytics `
            --consistent-read --projection-expression 'event_id, flag_name, user_id' `
            --query $query --output json --no-cli-pager
        if ($LASTEXITCODE -ne 0) { throw 'Nao foi possivel consultar a tabela DynamoDB.' }
        $events = @(($items -join "`n") | ConvertFrom-Json)
        if ($events.Count -gt 0) { $found = $true; break }
        Start-Sleep -Seconds 5
    } while ((Get-Date) -lt $deadline)
    if (-not $found) {
        throw 'Nenhum evento de teste apareceu no DynamoDB em 90 segundos; confira os logs de evaluation e analytics.'
    }
    Write-Output 'Evento de teste confirmado no DynamoDB, apos passagem pelo SQS e analytics.'
    Write-Output "Flag de teste criada: $flagName"
} finally {
    foreach ($process in $forwards) {
        if (-not $process.HasExited) { Stop-Process -Id $process.Id -ErrorAction Continue }
        $process.Dispose()
    }
}
