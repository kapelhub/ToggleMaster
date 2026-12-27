# Infraestrutura Terraform

Os modulos descrevem a infraestrutura da fase 3: rede, EKS com node group,
tres bancos PostgreSQL no RDS, Redis no ElastiCache, SQS, DynamoDB e cinco
repositorios ECR. O bucket do backend foi criado separadamente; os recursos
principais descritos pelo Terraform ainda nao foram provisionados.

A rede possui subnets publicas e privadas em duas zonas e um NAT Gateway
compartilhado. Por ser unico, o NAT nao oferece alta disponibilidade entre
zonas; os bancos e o Redis tambem usam configuracoes de laboratorio, nao de
alta disponibilidade.

O modulo local e a separacao entre `main.tf`, `variables.tf`, `outputs.tf`
e `dev.tfvars` seguem a organizacao apresentada nas aulas de IaC:
[modulos](https://github.com/kauaisg/infra-as-code-fiap/tree/main/aula3)
e [backend remoto](https://github.com/kauaisg/infra-as-code-fiap/tree/main/aula2).

## Antes de executar

- Instale Terraform 1.10 ou superior, dentro da versao principal 1.
- Tenha uma conta AWS e credenciais validas. No AWS Academy, use tambem o
  token temporario da sessao. Nunca coloque credenciais no repositorio.
- Use um bucket S3 **ja existente** para o state, com versionamento e acesso
  restrito. O bucket deve permitir leitura, escrita e remocao do arquivo de
  lock `*.tflock`, alem do acesso ao state. O backend nao cria seu proprio
  bucket.
- Confira os custos de EKS, EC2, RDS, ElastiCache, NAT Gateway e demais
  recursos, alem das permissoes e cotas da conta, antes de aplicar. Nenhum
  recurso de infraestrutura e criado por `init`, `validate` ou `plan`.
- As instancias RDS usam senha gerenciada pelo Secrets Manager. O state nao
  recebe as senhas, mas ainda contem dados de infraestrutura e precisa ser
  protegido. O laboratorio usa `skip_final_snapshot = true`: ao destruir um
  banco, nao sera criado snapshot final e os backups automatizados serao
  excluidos. Decida como preservar os dados antes de destruir qualquer banco.

## Inicializar e planejar

Na pasta `terraform`, copie `backend.hcl.example` para `backend.hcl` e
configure o nome do bucket, a regiao e uma chave exclusiva para o ambiente.
O arquivo local `backend.hcl` e ignorado pelo Git. Nao coloque credenciais
nele: o Terraform pode armazenar configuracoes do backend em arquivos locais.

Copie `local.auto.tfvars.example` para `local.auto.tfvars` e configure os
ARNs das roles existentes e o CIDR publico autorizado para acessar a API do
EKS. O arquivo local tambem e ignorado pelo Git. No AWS Academy, informe o
ARN da LabRole nas duas variaveis e confira na conta se ela tem as relacoes
de confianca e permissoes necessarias para EKS e EC2. Este codigo nao cria
roles nem policies IAM. Em conta pessoal, podem ser usadas roles existentes
separadas e com os acessos necessarios.

```powershell
if (-not (Test-Path backend.hcl)) { Copy-Item backend.hcl.example backend.hcl }
if (-not (Test-Path local.auto.tfvars)) { Copy-Item local.auto.tfvars.example local.auto.tfvars }
# Edite ambos os arquivos antes de continuar.
aws sts get-caller-identity
terraform init -reconfigure '-backend-config=backend.hcl'
terraform fmt -check -recursive
terraform validate
terraform test
terraform plan '-var-file=dev.tfvars'
```

O arquivo `dev.tfvars` contem valores de exemplo, sem credenciais. Confira a
regiao, as zonas e os CIDRs antes de planejar. Consulte o plano e os custos
antes de executar `terraform apply '-var-file=dev.tfvars'` manualmente. Os
testes usam um provedor simulado e nao criam recursos na AWS.

O DynamoDB usa o nome exigido `ToggleMasterAnalytics` e os repositorios ECR
usam os nomes dos servicos. Por isso, mais de uma instalacao na mesma conta e
regiao exige tratar eventuais conflitos de nomes.

Consulte [GitOps](../gitops/README.md) para os passos posteriores de
configuracao do cluster, credenciais e deploy.
