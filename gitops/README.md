# GitOps e pipelines

Os manifestos dos cinco serviços ficam em `apps/`. O Kustomize usa os arquivos
SQL de cada serviço para gerar ConfigMaps e Jobs de inicialização. O Argo CD
executa esses Jobs antes dos Deployments. Os scripts rodam novamente nas
sincronizações, mas não substituem migrações versionadas em produção.

O workflow [services.yml](../.github/workflows/services.yml) executa build,
testes, lint, SAST, SCA e análise das imagens para os cinco serviços. Ele roda
em pull requests, pushes na `main` e execuções manuais. O Trivy bloqueia
vulnerabilidades críticas. O gosec e o Bandit bloqueiam achados de severidade
alta, pois usam outra classificação.

Depois das análises, o pipeline publica as imagens no ECR e atualiza suas tags
no GitOps com o hash do commit. A publicação acontece apenas em pushes ou
execuções manuais na `main`. Alterações apenas em `gitops/` também iniciam o
pipeline, mas o commit automático feito com `GITHUB_TOKEN` não inicia outra
execução.

O `evaluation-service` limita os destinos HTTP aos serviços configurados,
escapa o nome da flag no caminho e não segue redirecionamentos. Há duas
exceções para a regra G704 porque o gosec não reconhece essas validações.
Testes verificam o comportamento e as demais regras continuam ativas.

## Validar localmente

Na raiz do repositório:

```powershell
kubectl kustomize .
```

Confira as imagens e os endereços em `apps/`. Uma nova instalação pode usar
endpoints e tags diferentes dos atuais.

## Implantação e recriação

Uma primeira instalação foi testada na AWS, mas a recriação completa e as
alterações mais recentes ainda não foram validadas. Confira custos, permissões
e dados expostos antes de provisionar ou publicar. O repositório é público:
não inclua credenciais, senhas ou chaves.

1. **Revise o PR.** O CI do PR não publica imagens. Se o merge acontecer antes
   da criação dos ECRs ou da configuração das credenciais, a publicação na
   `main` falhará. Nesse caso, execute o pipeline manualmente depois.
2. **Provisione a infraestrutura.** Siga o
   [roteiro Terraform](../terraform/README.md), gere e revise um novo plan.
   O texto de um plan anterior não é um plano executável. Antes do apply,
   confira custos, cotas, permissões, região e o CIDR de acesso ao EKS.
   Depois, confirme que EKS, bancos, Redis, fila e ECR estão disponíveis.
   Mantenha o state remoto e o bucket protegidos.
3. **Configure o CI no GitHub.** Cadastre as variáveis `AWS_ACCOUNT_ID` e
   `AWS_REGION` e os secrets `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` e
   `AWS_SESSION_TOKEN` da mesma sessão temporária. Renove os três secrets
   quando expirarem. Prefira federação de curta duração quando disponível.
   A identidade precisa consultar, baixar e publicar nos cinco ECRs. O job
   GitOps solicita `contents: write` e faz push direto na `main`. Confira as
   permissões e regras de proteção. Se o push for bloqueado, será necessário
   outro fluxo, como um PR.
4. **Atualize a configuração e publique as imagens.** Obtenha
   `sqs_queue_url`, `redis_endpoint` e os demais valores com
   `terraform output` na pasta `terraform`. Atualize `apps/config.env`,
   mantendo `rediss://` e a porta `6379`. Revise os dados antes de publicá-los
   no repositório e envie a configuração para a `main` por um PR. Se os ECRs
   foram apagados, dispare o workflow manualmente depois que esta versão
   estiver na `main`:

   ```powershell
   gh workflow run services.yml --ref main
   gh run list --workflow services.yml --branch main --limit 1
   ```

   Acompanhe a execução no GitHub Actions. As tags da instalação anterior
   apontam para imagens removidas. Após a publicação, confira se o commit
   automático atualizou as cinco tags em `apps/kustomization.yaml`. O Argo
   acompanha a `main`, não a branch `fase-3`.

   O job GitOps usa o hash da execução e falha se a `main` mudar antes da
   atualização. Em novas execuções para a mesma tag, o workflow baixa e
   analisa novamente a imagem existente. Restrinja quem pode publicar ou
   remover imagens no ECR, pois o fluxo confia na origem dessas tags.
5. **Configure o acesso e os Secrets do cluster.** Confirme a conta e o
   contexto antes de operar o cluster. Atualize o kubeconfig com o output
   `eks_cluster_name` e crie o namespace `togglemaster`. Os outputs
   `database_endpoints` e `database_secret_arns` identificam os bancos e
   suas credenciais no Secrets Manager. Crie o `auth-secrets` com
   `DATABASE_URL` e uma `MASTER_KEY` forte e exclusiva. Crie também
   `flag-secrets` e `targeting-secrets` com a `DATABASE_URL` de cada banco.
   Esses Secrets não devem ser incluídos no Git.

   As bases são `auth_db`, `flags_db` e `targeting_db`, respectivamente. Use
   `sslmode=require` e codifique caracteres especiais na URL. Não exponha os
   valores em argumentos, histórico ou logs. Se usar arquivos temporários,
   restrinja o acesso e remova-os com segurança após o uso. Restrinja também
   o RBAC e o acesso ao cluster: base64 não criptografa Kubernetes Secrets.

   Na raiz, com Terraform no PATH, execute
   `.\gitops\operacoes\bootstrap-db-secrets.ps1`. O script obtém os dados em
   memória e não sobrescreve Secrets existentes. Em caso de falha parcial,
   confira o que foi criado antes de tentar novamente.
6. **Configure o acesso AWS dos serviços.** O evaluation envia eventos ao
   SQS. O analytics consome e remove mensagens e grava no DynamoDB. Configure
   uma identidade apropriada sem chaves estáticas nos manifestos. No Academy,
   confirme as permissões efetivas da LabRole: a simulação IAM anterior não
   garante acesso no cluster.

   Para um laboratório confiável, a opção Terraform
   `allow_lab_pod_node_role = true` cria os nós com IMDSv2 obrigatório e hop
   limit 2, inclusive em novas instâncias do node group. Ela vem desativada
   por padrão.

   **Atenção:** outros pods com acesso ao IMDS também poderão usar a role do
   nó. Não use essa opção com workloads não confiáveis ou em produção.
   Prefira identidades por serviço com privilégio mínimo.

   Para ativá-la, acrescente `allow_lab_pod_node_role = true` ao arquivo
   `terraform/local.auto.tfvars`, ignorado pelo Git, antes de `plan` e `apply`.
   Preserve as demais variáveis locais. Ainda precisamos confirmar a permissão
   para criar launch templates e testar a recriação no Academy. Alterar essa
   opção com um node group existente pode exigir substituição, causar
   indisponibilidade e gerar custos adicionais.
7. **Instale o Argo CD e sincronize.** Com as imagens publicadas, a
   configuração na `main`, os três Secrets de banco criados e `kubectl`
   apontando para o cluster correto, execute na raiz:

   ```powershell
   helm repo add argo https://argoproj.github.io/argo-helm
   helm repo update
   helm upgrade --install argocd argo/argo-cd --namespace argocd --create-namespace --version 10.20.14 --wait
   kubectl apply -f gitops/argocd/application.yaml
   ```

   O Application sincroniza automaticamente. Se o repositório for privado,
   configure também o acesso de leitura do Argo CD. Os ConfigMaps de schema
   são aplicados antes dos Jobs, que precisam dos Secrets e da conexão com os
   bancos. Confira a sincronização e a disponibilidade dos serviços.

   Se os nós não aparecerem após uma manutenção do Academy, confirme que o
   laboratório está ativo e verifique `kubectl get nodes`, a saúde do node
   group e os logs de inicialização das instâncias EC2. Na instalação
   anterior, o `nodeadm` recebeu uma negação da organização durante a
   manutenção. Reiniciar as instâncias depois que o laboratório voltou
   resolveu aquele caso, mas pode não resolver outras falhas. Avalie o impacto
   e identifique os nós corretos antes de reiniciá-los:

   ```powershell
   $asg = aws eks describe-nodegroup --region us-east-1 --cluster-name togglemaster-dev --nodegroup-name togglemaster-dev-nodes --query 'nodegroup.resources.autoScalingGroups[0].name' --output text
   aws autoscaling describe-auto-scaling-groups --region us-east-1 --auto-scaling-group-names $asg --query 'AutoScalingGroups[0].Instances[*].[InstanceId,LifecycleState,HealthStatus]' --output table
   ```

   Confirme conta, região, nomes e IDs antes de qualquer reinício. O console
   EC2 pode conter informações sensíveis. Não publique sua saída.
8. **Crie a chave do evaluation.** Quando o auth-service estiver pronto,
   acesse-o por `kubectl port-forward` e crie a chave em `POST /admin/keys`
   usando a `MASTER_KEY`, conforme [auth-service](../auth-service/README.md).
   Proteja a requisição e a resposta contra histórico e logs: a chave aparece
   uma única vez. Crie fora do Git `evaluation-secrets` com `SERVICE_API_KEY`.
   Até lá, o pod de evaluation aguarda esse Secret.

   Para gerar a chave sem imprimi-la, mantenha aberto em um terminal:

   ```powershell
   kubectl -n togglemaster port-forward service/auth-service 18001:8001 --address 127.0.0.1
   ```

   Em outro terminal, execute
   `.\gitops\operacoes\bootstrap-evaluation-secret.ps1`. Ao terminar, encerre
   o port-forward. O script não sobrescreve um Secret existente. Confira se
   todos os Deployments ficam prontos.
9. **Teste o fluxo.** Crie uma flag e uma regra, avalie a flag e confira o
   registro no DynamoDB. Verifique também o Argo CD e os jobs de CI.
   O script `.\gitops\operacoes\test-fluxo-fase3.ps1` usa port-forward,
   cria uma flag e uma regra com nomes únicos e confirma o evento no
   DynamoDB. Os dados de teste permanecem até serem removidos ou o ambiente
   ser destruído. As permissões e o fluxo precisam ser validados na nova
   instalação, sem expor chaves ou dados sensíveis.

Os scripts usam `us-east-1` e `togglemaster-dev` por padrão. Consulte os
parâmetros de cada um para mudar a região, o cluster ou o executável do
Terraform. Resolva erros de rede, permissões ou credenciais expiradas antes de
continuar.

## Roteiro da demonstração

O vídeo pode seguir esta ordem, com margem para o limite de 20 minutos.
Use os resultados reais da recriação e não mostre credenciais ou dados
sensíveis.

1. **0-2 min: contexto e arquitetura.** Apresente o ToggleMaster e os cinco
   serviços. Explique o papel do Terraform, do pipeline e do Argo CD.
2. **2-5 min: infraestrutura.** Mostre os módulos Terraform e, após a
   recriação, os recursos na AWS: VPC, EKS, bancos, Redis, SQS e DynamoDB.
   Explique o state remoto em S3 e o uso da LabRole no Academy, sem exibir
   o conteúdo do state.
3. **5-9 min: bloqueio de segurança.** Em uma branch e um PR de demonstração,
   inclua temporariamente `flag-service/demo_sast.py` com o exemplo abaixo,
   sem chamá-lo em nenhum lugar. A regra B605 do Bandit deve falhar com
   severidade alta:

   ```python
   import os

   def exemplo(entrada):
       os.system(entrada)
   ```

   Mostre a falha no PR, remova o arquivo e mostre a nova execução passando.
   Não integre a versão insegura. Commits enviados a um repositório público
   podem permanecer no histórico. O exemplo foi testado localmente. Confirme
   o resultado no GitHub antes da gravação.
4. **9-12 min: CI e GitOps.** Depois da correção, com a AWS e as credenciais
   prontas, mostre o pipeline aprovado, a publicação das imagens no ECR e o
   commit que atualiza as tags no GitOps. O PR não publica imagens: isso
   acontece na `main`.
5. **12-15 min: Argo CD.** Mostre a detecção da mudança e a sincronização
   automática na interface, incluindo os cinco serviços.
6. **15-17 min: fluxo funcional.** Mostre a criação da flag e da regra, duas
   avaliações, cache MISS/HIT e o evento no DynamoDB. O script
   `operacoes/test-fluxo-fase3.ps1` faz essas verificações.
7. **17-19 min: decisões e encerramento.** Explique os desafios do Academy e
   o risco de outros pods acessarem a role do nó quando a opção de IMDS para
   laboratório está ativada. Mostre a estimativa de custos e explique a
   destruição dos recursos, com preservação do bucket do state.

O relatório em PDF ou TXT deve conter os nomes dos participantes, links da
documentação e do vídeo, resumo dos desafios e decisões e um print da
estimativa de custos AWS.

## Encerramento e custos

Antes da destruição, decida quais dados precisam ser preservados. A
configuração atual não cria snapshot final do RDS e exclui backups
automáticos ao remover os bancos. Se necessário, planeje e verifique
snapshots manuais ou altere a política antes da destruição. Considere também
os dados do DynamoDB e as mensagens no SQS.

Revise um `terraform plan -destroy` com o mesmo arquivo de variáveis antes
de executar a destruição. Nesta configuração, o ECR não permite excluir
repositórios com imagens. Decida se elas devem ser preservadas ou removidas.

O comando `.\gitops\operacoes\destroy-fase3.ps1 -StateBucket NOME_DO_BUCKET`
verifica o backend, pede confirmação para apagar as imagens e pede outra
confirmação no Terraform. Se a exclusão for parcial, examine o state e os
recursos antes de tentar novamente. O script não remove o bucket.

Confira no console os recursos e custos restantes, inclusive snapshots,
Secrets Manager e armazenamento. O bucket do state foi criado separadamente
e não é removido pelo Terraform. Preserve-o enquanto for necessário.
