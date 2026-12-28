# ToggleMaster

ToggleMaster é uma plataforma de feature flags organizada em microsserviços.
Ela permite criar flags, definir regras de segmentação e avaliar flags para
usuários.

## Componentes

O `auth-service` cria e valida chaves de API. O `flag-service` gerencia as
flags e o `targeting-service` cuida das regras de segmentação.

O `evaluation-service` avalia as flags e usa Redis como cache. O
`analytics-service` consome eventos do SQS e grava os registros no DynamoDB.

Os serviços usam Go ou Python. O PostgreSQL armazena chaves, flags e regras.
Este repositório inclui a execução local via Docker Compose e os manifestos
Kubernetes da fase 3.

## Fase 3

A infraestrutura como código está em [terraform/](./terraform/README.md).
Os manifestos e os passos de configuração estão em [gitops/](./gitops/README.md).
O workflow dos cinco serviços está em
[services.yml](./.github/workflows/services.yml).

Uma primeira implantação e o fluxo entre os serviços foram testados na AWS.
Depois, os recursos foram destruídos e o bucket do state foi preservado.
A recriação completa e as alterações posteriores ainda precisam ser testadas
na AWS.

## Executar localmente

É necessário ter Docker Desktop com Docker Compose.

1. Crie o arquivo de configuração e defina os valores para as variáveis locais:

   ```powershell
   Copy-Item .env.example .env
   ```

2. Inicie os serviços e as dependências:

   ```powershell
   docker compose up --build -d
   ```

3. Gere uma chave para o `evaluation-service` com a `MASTER_KEY` definida no `.env`:

   ```powershell
   curl.exe -X POST http://localhost:8001/admin/keys `
     -H "Authorization: Bearer SEU_MASTER_KEY" `
     -H "Content-Type: application/json" `
     -d '{"name":"evaluation-service"}'
   ```

   Copie a chave retornada para `SERVICE_API_KEY` no `.env` e recrie o serviço:

   ```powershell
   docker compose up -d --force-recreate evaluation-service
   ```

As portas locais são `8001` para auth, `8002` para flags, `8003` para
targeting, `8004` para evaluation e `8005` para analytics. Os bancos PostgreSQL
usam as portas `5431` a `5433`. O Redis usa `6379` e o DynamoDB Local usa
`8000`.

As bases locais de flags e regras começam vazias. Crie uma flag e uma regra
antes de avaliar. Para avaliar uma flag existente:

```powershell
curl.exe "http://localhost:8004/evaluate?user_id=user-123&flag_name=nome-da-flag"
```

## Analytics

No Compose, o DynamoDB é local. O envio e o consumo de eventos via SQS não
estão configurados por padrão. Para testar o fluxo completo de analytics,
configure uma fila SQS e as credenciais AWS necessárias. Nunca publique
credenciais ou valores reais do `.env`.