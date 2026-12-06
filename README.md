# tarefas
## Adicionar tarefas pelo Claude (MCP)

O app tem um servidor MCP (`supabase/functions/tarefas-mcp`) que roda como Edge Function no mesmo Supabase.
Ferramentas: `adicionar_tarefa`, `listar_tarefas`, `concluir_tarefa`, `editar_tarefa`.

**1. Banco** — no Supabase, SQL Editor › New query: cole `supabase-mcp.sql` e clique Run.

**2. Publicar a função** (uma vez, num computador com Node):
```bash
npx supabase login
npx supabase functions deploy tarefas-mcp --no-verify-jwt --project-ref cczqveaozswobnwsanoj
```
(`--no-verify-jwt` é necessário: a autenticação é feita pelo token pessoal, não pelo login do Supabase.)

**3. Gerar o link** — no app, toque em 👤 › 🤖 Conectar ao Claude › Gerar link. O link é copiado.

**4. No Claude** — Configurações › Conectores › Adicionar conector personalizado, cole o link.
No Claude Code: `claude mcp add --transport http tarefas "<link>"`.

Depois é só pedir: *"adiciona uma tarefa pra amanhã: pagar a conta de luz, prioridade alta"*.
A tarefa aparece na hora nos dois celulares. Para cortar o acesso, use "Desconectar" no app.
O link dá acesso às suas tarefas: não compartilhe.
