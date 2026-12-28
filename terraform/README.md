# Infraestrutura Terraform

Os módulos descrevem a infraestrutura da fase 3: rede, EKS com node group,
três bancos PostgreSQL no RDS, Redis no ElastiCache, SQS, DynamoDB e cinco
repositórios ECR. O bucket do backend foi criado separadamente e preservado
após a destruição dos recursos principais. A recriação ainda não foi testada.

A rede possui subnets públicas e privadas em duas zonas e um NAT Gateway
compartilhado. Como há apenas um NAT, ele não oferece alta disponibilidade
entre zonas. Os bancos e o Redis também usam configurações de laboratório,
sem alta disponibilidade.

Os módulos e a separação entre `main.tf`, `variables.tf`, `outputs.tf` e
`dev.tfvars` seguem a organização apresentada nas aulas de IaC sobre
[módulos](https://github.com/kauaisg/infra-as-code-fiap/tree/main/aula3)
e [backend remoto](https://github.com/kauaisg/infra-as-code-fiap/tree/main/aula2).

## Antes de executar

Instale o Terraform 1.10 ou superior, dentro da versão principal 1. Também
serão necessárias credenciais AWS válidas. No Academy, use o token temporário
da sessão. Nunca coloque credenciais no repositório.

Use um bucket S3 **já existente** para o state, com versionamento e acesso
restrito. O bucket deve permitir acesso ao state e leitura, escrita e remoção
do arquivo de lock `*.tflock`. O backend não cria seu próprio bucket.

Antes do apply, confira os custos de EKS, EC2, RDS, ElastiCache, NAT Gateway e
demais recursos. Confira também as permissões e cotas da conta. Os comandos
`init`, `validate` e `plan` não criam recursos de infraestrutura.

As instâncias RDS usam senhas gerenciadas pelo Secrets Manager. O state não
recebe essas senhas, mas contém dados de infraestrutura e precisa ser
protegido. O laboratório usa `skip_final_snapshot = true`. Ao destruir um
banco, não será criado snapshot final e os backups automáticos serão excluídos.
Decida como preservar os dados antes de destruir qualquer banco.

No Academy, a opção `allow_lab_pod_node_role` vem desativada. Ao defini-la
como `true`, o Terraform cria um launch template com IMDSv2 e hop limit 2
para os pods usarem a role do nó. Outros pods também podem acessar essa role.
Use a opção apenas em ambiente confiável e revise os riscos no
[roteiro GitOps](../gitops/README.md).

## Inicializar e planejar

Na pasta `terraform`, copie `backend.hcl.example` para `backend.hcl` e
configure o nome do bucket, a região e uma chave exclusiva para o ambiente.
O arquivo local `backend.hcl` é ignorado pelo Git. Não coloque credenciais
nele, pois o Terraform pode armazenar configurações do backend localmente.

Copie `local.auto.tfvars.example` para `local.auto.tfvars` e configure os
ARNs das roles existentes e o CIDR público autorizado a acessar a API do EKS.
Esse arquivo também é ignorado pelo Git. No AWS Academy, informe o ARN da
LabRole nas duas variáveis. Confira na conta se ela tem as relações de
confiança e permissões necessárias para EKS e EC2. Este código não cria roles
nem policies IAM. Em uma conta pessoal, podem ser usadas roles existentes e
separadas com os acessos necessários.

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

O arquivo `dev.tfvars` contém valores de exemplo, sem credenciais. Confira a
região, as zonas e os CIDRs antes de planejar. Revise o plano e os custos antes
de executar `terraform apply '-var-file=dev.tfvars'` manualmente. Os testes
usam um provedor simulado e não criam recursos na AWS.

O DynamoDB usa o nome exigido `ToggleMasterAnalytics` e os repositórios ECR
usam os nomes dos serviços. Por isso, mais de uma instalação na mesma conta e
região exige atenção a possíveis conflitos de nomes.

Consulte [GitOps](../gitops/README.md) para os passos de configuração do
cluster, das credenciais e do deploy.
