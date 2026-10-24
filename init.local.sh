#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

read_env_value() {
  local name="$1"
  local line
  local key
  local value

  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%$'\r'}"
    line="${line#"${line%%[![:space:]]*}"}"

    [[ -z "$line" || "$line" == \#* ]] && continue
    if [[ "$line" =~ ^export[[:space:]]+ ]]; then
      line="${line#export}"
      line="${line#"${line%%[![:space:]]*}"}"
    fi
    [[ "$line" == *=* ]] || continue

    key="${line%%=*}"
    key="${key%"${key##*[![:space:]]}"}"
    if [[ "$key" != "$name" ]]; then
      continue
    fi

    value="${line#*=}"
    value="${value#"${value%%[![:space:]]*}"}"
    case "$value" in
      \"*)
        value="${value#\"}"
        value="${value%%\"*}"
        ;;
      \'*)
        value="${value#\'}"
        value="${value%%\'*}"
        ;;
      *)
        value="${value%%[[:space:]]#*}"
        value="${value%"${value##*[![:space:]]}"}"
        ;;
    esac
    printf '%s' "$value"
    return 0
  done < .env

  return 0
}

if [[ ! -f .env ]]; then
  echo "❌ Arquivo .env não encontrado na raiz do projeto." >&2
  exit 1
fi

MASTER_KEY=$(read_env_value MASTER_KEY)
if [[ -z "$MASTER_KEY" ]]; then
  echo "❌ MASTER_KEY não está definida no .env da raiz." >&2
  exit 1
fi

SERVICE_API_KEY=$(read_env_value SERVICE_API_KEY)

echo "🚀 Iniciando dependências e serviços, sem iniciar evaluation antes da chave..."
docker compose up --build --detach --wait --wait-timeout 120 \
  postgres-auth postgres-flag postgres-targeting \
  redis-cache dynamodb-local auth-service flag-service targeting-service analytics-service

echo "🗄️ Aplicando tabelas SQL nos respectivos bancos..."
docker compose exec -T postgres-auth sh -c 'exec psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < ./auth-service/db/init.sql
docker compose exec -T postgres-flag sh -c 'exec psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < ./flag-service/db/init.sql
docker compose exec -T postgres-targeting sh -c 'exec psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < ./targeting-service/db/init.sql

echo "⏳ Aguardando auth-service ficar pronto..."
for attempt in {1..30}; do
  if curl -fsS http://localhost:8001/health >/dev/null; then
    break
  fi
  if [ "$attempt" -eq 30 ]; then
    echo "❌ auth-service não ficou pronto após 60 segundos." >&2
    exit 1
  fi
  sleep 2
done

validate_service_key() {
  local key="$1"
  local status

  if ! status=$(curl -sS -o /dev/null -w '%{http_code}' \
    -H "Authorization: Bearer ${key}" \
    http://localhost:8001/validate); then
    echo "❌ Não foi possível consultar auth-service para validar a chave." >&2
    return 2
  fi

  printf '%s' "$status"
}

if [[ -n "$SERVICE_API_KEY" ]]; then
  VALIDATION_STATUS=$(validate_service_key "$SERVICE_API_KEY") || exit $?
  case "$VALIDATION_STATUS" in
    200)
      echo "✅ Chave de serviço existente validada; será reutilizada."
      ;;
    401)
      echo "⚠️ Chave salva não é mais válida; será criada uma substituta."
      SERVICE_API_KEY=""
      ;;
    *)
      echo "❌ Auth-service retornou HTTP ${VALIDATION_STATUS}; não vou substituir a chave." >&2
      exit 1
      ;;
  esac
fi

if [[ -z "$SERVICE_API_KEY" ]]; then
  echo "🔑 Criando chave de API para o Evaluation..."
  if ! RESPONSE=$(curl -fsS -X POST http://localhost:8001/admin/keys \
      -H "Content-Type: application/json" \
      -H "Authorization: Bearer ${MASTER_KEY}" \
      -d '{"name": "evaluation-service-key"}'); then
    echo "❌ Não foi possível criar a chave no auth-service." >&2
    exit 1
  fi

  SERVICE_API_KEY=$(printf '%s' "$RESPONSE" | sed -n 's/.*"key":"\([^"]*\)".*/\1/p')
  if [[ -z "$SERVICE_API_KEY" ]]; then
    echo "❌ Auth-service não retornou uma chave de API." >&2
    exit 1
  fi

  VALIDATION_STATUS=$(validate_service_key "$SERVICE_API_KEY") || exit $?
  if [[ "$VALIDATION_STATUS" != "200" ]]; then
    echo "❌ A chave recém-criada não foi aceita pelo auth-service (HTTP ${VALIDATION_STATUS})." >&2
    exit 1
  fi

  ENV_TMP=$(mktemp .env.XXXXXX)
  trap 'rm -f "$ENV_TMP"' EXIT
  awk '
    {
      line = $0
      sub(/^[[:space:]]*/, "", line)
      sub(/^export[[:space:]]+/, "", line)
      key = line
      sub(/[[:space:]]*=.*/, "", key)
      gsub(/[[:space:]]/, "", key)
      if (key != "SERVICE_API_KEY") print $0
    }
  ' .env > "$ENV_TMP"
  printf 'SERVICE_API_KEY=%s\n' "$SERVICE_API_KEY" >> "$ENV_TMP"
  mv "$ENV_TMP" .env
  trap - EXIT
  echo "✅ Chave de serviço salva no .env local (não será exibida)."
fi

echo "🔄 Iniciando evaluation-service com a chave persistida..."
SERVICE_API_KEY="$SERVICE_API_KEY" docker compose up -d --wait --wait-timeout 120 evaluation-service

echo "🎯 Ambiente local pronto para receber testes de requisições!"
