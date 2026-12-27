# ToggleMaster

ToggleMaster e uma plataforma de feature flags organizada em microsservicos. Ela permite gerenciar flags, definir regras de segmentacao e avaliar flags para usuarios.

## Componentes

- `auth-service`: cria e valida chaves de API.
- `flag-service`: gerencia definicoes de flags.
- `targeting-service`: gerencia regras de segmentacao.
- `evaluation-service`: avalia flags e usa Redis como cache.
- `analytics-service`: consome eventos do SQS e grava registros no DynamoDB.

Os servicos usam Go ou Python. PostgreSQL armazena chaves, flags e regras; Redis acelera avaliacoes. A configuracao Kubernetes do laboratorio fica fora deste repositorio; a execucao documentada aqui e via Docker Compose.

## Fase 3

A infraestrutura como codigo esta sendo iniciada em [terraform/](./terraform/README.md).
Os manifestos e os passos de configuracao estao em [gitops/](./gitops/README.md),
e o workflow dos cinco servicos esta em
[services.yml](./.github/workflows/services.yml).
O provisionamento, a configuracao da conta e a publicacao ainda precisam ser
realizados e validados no ambiente AWS.

## Executar localmente

Requisitos: Docker Desktop com Docker Compose.

1. Crie o arquivo de configuracao local e defina valores locais para as variaveis:

   ```powershell
   Copy-Item .env.example .env
   ```

2. Inicie os servicos e dependencias:

   ```powershell
   docker compose up --build -d
   ```

3. Gere uma chave para o `evaluation-service` usando o `MASTER_KEY` definido no `.env`:

   ```powershell
   curl.exe -X POST http://localhost:8001/admin/keys `
     -H "Authorization: Bearer SEU_MASTER_KEY" `
     -H "Content-Type: application/json" `
     -d '{"name":"evaluation-service"}'
   ```

   Copie a chave retornada para `SERVICE_API_KEY` no `.env` e recrie o servico:

   ```powershell
   docker compose up -d --force-recreate evaluation-service
   ```

As portas locais sao `8001` (auth), `8002` (flags), `8003` (targeting), `8004` (evaluation) e `8005` (analytics). Os bancos PostgreSQL usam as portas `5431` a `5433`, Redis usa `6379` e DynamoDB Local usa `8000`.

As bases locais de flags e regras comecam vazias; crie uma flag e uma regra antes de avaliar. Para avaliar uma flag existente:

```powershell
curl.exe "http://localhost:8004/evaluate?user_id=user-123&flag_name=nome-da-flag"
```

## Analytics

No Compose, o DynamoDB e local. O envio e consumo de eventos via SQS nao esta configurado por padrao; para testar o fluxo completo de analytics, configure uma fila SQS e as credenciais AWS apropriadas. Nunca publique credenciais ou valores reais no `.env`.