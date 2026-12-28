# GitOps e pipelines

Os manifestos dos cinco servicos estao em `apps/`. O Kustomize da raiz usa
os arquivos SQL existentes em cada servico para gerar ConfigMaps e Jobs de
inicializacao. O Argo CD executa esses Jobs antes dos Deployments; os
scripts SQL sao executados novamente nas sincronizacoes e nao substituem
um sistema de migracoes versionadas para producao.

O workflow [services.yml](../.github/workflows/services.yml) executa uma
matriz para os cinco servicos em pull requests e pushes na `main`. Ele
compila/testa, executa lint, SAST com gosec/Bandit, SCA com Trivy e scan
das imagens. O Trivy bloqueia vulnerabilidades criticas; gosec e Bandit
bloqueiam achados de severidade alta, pois essas ferramentas nao usam a
mesma classificacao de criticidade. A imagem so e publicada no ECR em
pushes na `main` depois dos scans. Em seguida, o workflow atualiza as cinco
tags no GitOps com o hash do commit. Uma alteracao somente em `gitops/` nao
inicia outro workflow de push.

O `evaluation-service` limita o destino HTTP aos servicos configurados,
escapa o nome da flag no caminho e nao segue redirecionamentos. As duas
excecoes pontuais de G704 nesse codigo existem porque o gosec nao reconhece
essas validacoes; testes verificam o comportamento. As demais regras
continuam ativas.

## Validar localmente

Na raiz do repositorio:

```powershell
kubectl kustomize .
```

As imagens `example.invalid` e os valores `REPLACE_WITH_...` sao marcadores,
nao configuracoes funcionais.

## Roteiro para a primeira implantacao

Este roteiro ainda nao foi executado de ponta a ponta. Nao execute o apply,
publique alteracoes nem destrua recursos sem revisar custos e obter aprovacao.
O repositorio atual e publico: nao publique credenciais, senhas, chaves nem
dados sensiveis; considere tambem a exposicao de nomes e endpoints internos.

1. **Preparar a entrega.** Revise as alteracoes e abra um PR da `fase-3`
   para `main` quando autorizado. O CI do PR nao publica imagens. Antes de
   fazer o merge, confira custos, cotas, acesso AWS Academy, regiao, CIDR
   publico de acesso ao EKS e permissoes efetivas. Credenciais e IP podem
   mudar. A simulacao IAM nao garante permissoes reais.
2. **Provisionar somente com aprovacao.** Siga o
   [roteiro Terraform](../terraform/README.md), gere um novo plan e revise-o.
   O texto do plan anterior nao e um plano executavel. Depois da aprovacao,
   aplique e confirme que EKS, bancos, Redis, fila e ECR estao disponiveis.
   Mantenha o state remoto e o bucket protegidos.
3. **Configurar CI no GitHub.** Cadastre as variaveis `AWS_ACCOUNT_ID` e
   `AWS_REGION` e os secrets `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` e
   `AWS_SESSION_TOKEN` da mesma sessao temporaria. Renove os tres secrets
   quando expirarem. Prefira federacao de curta duracao quando disponivel.
   A identidade precisa consultar, baixar e publicar nos cinco ECRs. O job
   GitOps solicita `contents: write` e faz push diretamente na `main`;
   confira as permissoes do workflow e regras de protecao. Se o push for
   bloqueado, sera necessario outro fluxo aprovado, por exemplo um PR.
4. **Preparar a configuracao e publicar.** Obtenha `sqs_queue_url`,
   `redis_endpoint` e os demais valores com `terraform output` na pasta
   `terraform`. Atualize `apps/config.env`, mantendo `rediss://` e a porta
   `6379`. Revise as informacoes antes de publica-las no repositorio publico.
   Inclua a configuracao no PR e faca o merge somente quando autorizado e
   depois de o ECR e as credenciais estarem prontos. Apos o push na `main`,
   confira que todas as imagens passaram nos scans, foram publicadas e que
   o commit automatico atualizou as cinco tags em `apps/kustomization.yaml`.
   O Argo acompanha a `main`, nao a branch `fase-3`. Se a `main` avancar
   durante a atualizacao, o job falhara em vez de publicar uma versao antiga.
   Em repeticoes, o workflow baixa a tag imutavel ja existente e a analisa
   novamente antes de reutiliza-la. Restrinja quem pode publicar ou remover
   imagens no ECR: o fluxo confia na origem das tags existentes.
5. **Preparar acesso e Secrets do cluster.** Confirme o contexto e a conta
   antes de operar o cluster. Atualize o kubeconfig com o nome do output
   `eks_cluster_name` e crie o namespace `togglemaster`. Obtenha os
   `database_endpoints` e `database_secret_arns` dos outputs; recupere as
   credenciais no Secrets Manager sem exibi-las em logs. Crie, fora do Git:
   - `auth-secrets`: `DATABASE_URL` e uma `MASTER_KEY` forte e exclusiva;
   - `flag-secrets` e `targeting-secrets`: `DATABASE_URL` de cada banco.

   As bases sao `auth_db`, `flags_db` e `targeting_db`, respectivamente.
   Use `sslmode=require` e codifique caracteres especiais na URL. Evite
   valores em argumentos de comandos, historico e logs; arquivos temporarios
   de segredo exigem acesso restrito e remocao segura apos o uso. Restrinja
   RBAC e acesso ao cluster: base64 nao criptografa Kubernetes Secrets.
6. **Confirmar acesso AWS dos workloads.** Evaluation precisa enviar ao
   SQS; analytics precisa consumir e remover mensagens e gravar no DynamoDB.
   Configure uma identidade AWS apropriada sem chaves estaticas em
   manifestos. No Academy, confirme o mecanismo e as permissoes efetivas da
   LabRole; a simulacao IAM anterior nao garante acesso no cluster.
7. **Instalar Argo CD e sincronizar.** Com imagens publicadas, configuracao
   na `main`, os tres Secrets de banco criados e `kubectl` apontando para o
   cluster correto, execute na raiz:

   ```powershell
   helm repo add argo https://argoproj.github.io/argo-helm
   helm repo update
   helm upgrade --install argocd argo/argo-cd --namespace argocd --create-namespace --version 10.20.14 --wait
   kubectl apply -f gitops/argocd/application.yaml
   ```

   O Application sincroniza automaticamente. Para repositorio privado,
   configure tambem acesso de leitura do Argo CD. Os ConfigMaps de schema
   sao aplicados antes dos Jobs, que precisam dos Secrets e da conectividade
   aos bancos. Confira a sincronizacao e a disponibilidade dos servicos.
8. **Criar a chave de evaluation.** Apos o auth-service ficar pronto, acesse-o
   por `kubectl port-forward` e crie a chave pelo endpoint `POST /admin/keys`
   com a `MASTER_KEY`, conforme [auth-service](../auth-service/README.md).
   Proteja a requisicao e a resposta contra historico e logs. A chave aparece
   uma unica vez. Crie fora do Git `evaluation-secrets` com a chave
   `SERVICE_API_KEY`; ate entao, o pod de evaluation aguarda esse Secret.
   Confirme que todos os Deployments ficam prontos.
9. **Demonstrar.** Por port-forward, crie uma flag e uma regra e avalie a
   flag. Confirme tambem o evento na fila e o registro no DynamoDB, sem
   publicar chaves ou dados sensiveis. Verifique a interface do Argo CD e os
   resultados dos jobs de CI. As permissoes e o fluxo real precisam ser
   validados no ambiente AWS.

## Encerramento e custos

- Antes de qualquer destruicao, decida quais dados precisam ser preservados.
  A configuracao atual nao cria snapshot final do RDS e exclui backups
  automatizados ao remover os bancos. Se for necessario preserva-los, planeje
  e verifique snapshots manuais ou altere a politica antes da destruicao.
  Planeje tambem a preservacao dos dados DynamoDB e mensagens SQS.
- Com aprovacao explicita, revise um `terraform plan -destroy` com o mesmo
  arquivo de variaveis e, somente depois, execute a destruicao. O ECR nao
  permite excluir repositorios nao vazios nesta configuracao: decida se as
  imagens devem ser preservadas ou removidas antes de prosseguir.
- Confirme no console os recursos e custos remanescentes, inclusive eventuais
  snapshots, Secrets Manager e armazenamento. O bucket do state foi criado
  separadamente e nao e removido pelo Terraform; preserve-o enquanto o state
  for necessario e avalie sua remocao separadamente.
