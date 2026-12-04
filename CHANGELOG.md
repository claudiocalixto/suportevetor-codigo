# Mudanças

## Em desenvolvimento (Máquina B, a partir do `17e27b2`)

### Instalação e atualização: arquivo em uso não é mais pulado (04/12/2026)

- **Problema:** no Console da máquina do técnico, o desenho não chegava ao cliente. A tela do Console era a da 1.1.7, mas a `librustdesk.dll` em `C:\Program Files\ConsoleTecnicoVetorSistemas` era de **28/11/2026**. Desde esse dia, todas as instalações e atualizações trocaram a tela e deixaram a DLL antiga.
- **Causa:**
  - a cópia final da instalação e da atualização (`copy_raw_cmd`, usada por `install_me` e `update_me`) é um `XCOPY /C`, que pula sem aviso o arquivo que outro processo ainda tem aberto;
  - na máquina havia dois processos do Console presos no fechamento: o `taskkill /F` respondia "não há ocorrência da tarefa em execução", mas eles continuavam segurando a DLL;
  - não havia serviço do Console reabrindo esses processos.
- **Resolvido na máquina, à mão:** a DLL travada foi renomeada (o Windows deixa renomear um arquivo carregado) e o instalador rodou em seguida.
- **Correção no instalador (`2_marca.ps1`, troca do `copy_raw_cmd` em `src/platform/windows.rs`):** antes do `XCOPY`, cada `.dll`, `.exe` e `data\app.so` do destino que não abre para gravação é renomeado para `*.<número>.cadena-antigo`.
  - O `XCOPY` grava o arquivo novo com o nome certo. O processo preso continua com o antigo até fechar.
  - Os `*.cadena-antigo` são apagados na instalação seguinte. Os que ainda estiverem presos ficam para a próxima.
  - Cada arquivo renomeado é registrado em `cadena-instalacao.log`, na pasta do programa.
  - A instalação manual e a atualização automática do `.exe` passam por essa cópia. A correção vale a partir do primeiro instalador que já a tenha.
  - O **MSI do Cliente** usa o Windows Installer e ficou como estava: com arquivo em uso, o MSI agenda a troca para a próxima reinicialização em vez de pular.
- **Testado** com arquivos travados de propósito (escrita negada e renomeação permitida, como uma DLL carregada):
  - sem a correção, o `XCOPY` pulava a DLL;
  - com a correção, a DLL e o `app.so` foram renomeados, os novos foram gravados, o arquivo livre foi trocado normalmente e o `.cadena-antigo` de uma vez anterior foi apagado.

### Cliente sem o botão do WhatsApp, como o Claudio deixou (04/12/2026)

- O Claudio tirou o botão "Chamar Suporte no WhatsApp" em 23/11 esvaziando o campo `WhatsApp` da marca da Vetor, que fica fora do repositório. A marca da Máquina B (`privado\marcas\vetor\marca.psd1`, de 12/11) ainda tinha o número, e o botão voltou no Cliente compilado na B.
- O campo foi esvaziado também na B. A versão anterior ficou em `marca.psd1.antes-sem-whatsapp-20261204`. O telefone do suporte continua no aviso da janela de aprovação.
- Nenhuma mudança de código: o `cadena_cliente.dart` já esconde o botão quando o campo está vazio.
- **Atenção:** a marca da B é de 12/11. Outras mudanças que o Claudio tenha feito na marca depois disso não estão na B.

### Compilado em 04/12/2026 (1.1.7, número 22, não publicado)

- **Console:** `suporte-v1.1.7-console-x64.exe` e o portátil, às 15:35, com o desenho, os registros do desenho e a correção da cópia. O Console foi compilado antes de o WhatsApp sair da marca, mas o botão só existe na tela do Cliente.
- **Cliente:** `suporte-v1.1.7-client-x64.exe` e o portátil às 16:29, e o `suporte-v1.1.7-client-x64.msi` assinado às 16:30, já sem o WhatsApp.
- Os arquivos ficam em `C:\rustdesk-server\cliente-vetor`. Os números são `numero.txt` = 22 e `versao-produto.txt` = 1.1.7. O próximo número da B é o 23.
- **Conferido no GitHub:** depois do `17e27b2` (25/11), o Claudio não enviou outro commit de código. A última release em `claudiocalixto/suportevetor` é a 1.1.0, e a 1.1.5 foi entregue por fora do GitHub. Os números 21 e 22 da B não batem com nenhuma versão dele.

### Desenhar na tela do cliente (1.1.7, número 22)

- **Pedido:** opção igual à do AnyDesk para marcar e desenhar na tela do cliente.
- **Console e Técnico (`cadena_desenho.dart`):** botão **Desenhar na tela** na barra do acesso. Ele abre uma barra de ferramentas à esquerda, que pode ser arrastada pela alça.
  - Ferramentas: ponteiro, caneta, linha, retângulo, retângulo cheio, círculo, círculo cheio, seta e borracha (clique no desenho). Também há cor (8 opções), apagar tudo e fechar, que também apaga.
  - Com uma ferramenta de desenho, o mouse não vai para o cliente. Com o ponteiro, o técnico volta a mexer no computador, e o desenho fica.
  - O Console desenha a mesma coisa por cima da imagem, sem esperar o vídeo.
  - Com cliente que não é Windows, aparece o aviso de que o desenho só funciona com clientes Windows.
- **Protocolo:** mensagem nova `cadena_desenho` (campo 900 do `Message`, JSON com a forma). Ela vai pela sessão (`session_set_common` com `cadena-desenho`), sem mexer na ponte Flutter/Rust. Clientes antigos (até 1.1.6) ignoram a mensagem.
- **Cliente (`cadena_desenho.rs`):** as formas aparecem na janela transparente que o RustDesk já usa para mostrar o cursor do técnico (`src/whiteboard`, processo `--whiteboard`).
  - A janela fica por cima de tudo e não pega cliques: o cliente continua usando o computador.
  - O cliente reenvia as formas nos primeiros segundos, porque o que chega antes de a janela abrir se perde.
  - Ao fechar o acesso, o desenho some. Funciona só no Windows 10 ou mais novo.
- **Espessura:** 4 px numa tela Full HD e proporcional em telas maiores. Formas cheias têm fundo meio transparente, para marcar sem esconder o que está embaixo.
- **Não depende do cursor do técnico:** o desenho abre a própria janela transparente (`register_whiteboard` com a chave `<conexão>-cadena-desenho`). Ele aparece mesmo sem a opção de mostrar o cursor ligada.
- **Registros para diagnóstico (04/12):** usam as 5 primeiras mensagens e depois uma a cada 100, para não encher o log.
  - **Console:** `CadenaTech: desenho enviado para <ID> (… bytes, n …, conexao ok|AUSENTE)`, em `%APPDATA%\ConsoleTecnicoVetorSistemas\log`.
  - **Cliente:** `CadenaTech: desenho recebido (acesso …)`, mais o motivo quando a forma é descartada (JSON inválido, ação desconhecida, Windows anterior ao 10, tamanho). Fica em `C:\Windows\ServiceProfiles\LocalService\AppData\Roaming\SuporteVetorSistemas\log`.
  - O `session_set_common` trata o `cadena-desenho` logo no começo e registra quando a sessão não é achada.
  - No Dart, uma falha no envio mostra um aviso uma vez (`_mandar` com `catchError`).
  - Para saber se uma DLL tem o desenho, procure o texto `desenho recebido`. A chave `cadena-desenho` não aparece como texto na DLL.
- **Testado em 04/12/2026** num acesso real, depois de corrigir a instalação do Console (seção acima): o desenho apareceu na tela do cliente.

### Chat dos atendimentos gravado no banco, pela API

- **Pedido:** salvar no banco de dados, pela API, as conversas do chat de cada sessão.
- **Quem envia:** o Técnico e o Console (`cadena_chat.dart`). Cada mensagem do atendimento, do técnico e do cliente, vai para `POST /api/cadena/chat` com o token da conta logada.
  - O que não foi enviado (sem internet, API fora do ar, sem login) fica numa fila em disco, `cadena_chat\_envio\<sessão>.json`. A fila é reenviada a cada minuto e quando o programa abre de novo.
  - Cada mensagem leva um `uid`, e a API ignora a repetida. Por isso o reenvio não duplica.
  - O envio usa o `http_service` do RustDesk, que respeita o proxy.
- **API:**
  - tabela nova **`cadena_chat`**: técnico (conta e nome), PC do técnico, ID e nome do computador do cliente, sessão, quem escreveu, texto e hora. Ela é criada pelo `sync` do `atualizar_api.ps1`;
  - limpeza automática no mesmo prazo dos acessos (`diasRegistros`).
- **Painel, B.I. > Detalhado:** coluna **Chat** com "Ver (N)", que abre a conversa do acesso: técnico à direita, cliente à esquerda, com nome, hora e separador de dia.
  - **Ligação ao acesso:** a conversa é ligada pelo computador do cliente e pelo horário do acesso, com 2 minutos de folga. Quando a conta do técnico é conhecida, aparecem só as mensagens dela (`GET /admin/bi/chat`).
  - **Acessos sobrepostos:** dois acessos do mesmo técnico ao mesmo computador, no mesmo horário (controle e arquivos, por exemplo), mostram a mesma conversa.
- **Testado** na API de teste (cópia do banco):
  - gravou 3 mensagens, e o reenvio delas foi ignorado;
  - sem token, a API devolveu 401;
  - a conversa apareceu no B.I.

### Cliente: chat novo na janela de aprovação (1.1.6, número 21)

- **Pedido:** levar ao Cliente o chat novo do Técnico e do Console.
- **`cadena_chat.dart`:** `CadenaChatCliente` usa a mesma tela do Técnico na lateral da janela de aprovação (`--cm`), no lugar do `ChatPage` do RustDesk (ligado pelo `2_marca.ps1` no `server_page.dart`).
  - Cabeçalho com o nome do técnico e "Suporte técnico · ID …".
  - As mensagens do técnico ficam à esquerda, com o nome dele; as do cliente ficam à direita, como "Você". Todas têm a hora.
  - Separadores de dia e de atendimento ("Atendimentos anteriores" e "Este atendimento"). O atendimento é a conexão mais a hora em que o programa abriu, porque o número da conexão recomeça a cada vez.
  - Histórico em disco por técnico (`cadena_chat\<id do técnico>.json`, 30 dias, até 400 mensagens). Enter envia e Shift+Enter quebra a linha.
- **Ficam só no Técnico e no Console:** o modo flutuante, o encaixado na lateral e a janela separada. A transferência de arquivos segue com o registro do RustDesk.
- **`ChatModel.insertMessage`:** passa a chave da conversa (`cadenaChatRegistrar(this, message, key)`).
- **Compilado em 03/12/2026:** `suporte-v1.1.6-client-x64.msi`, mais o `.exe` e o portátil.

### Console Técnico para o Mac

- **`macos.yml`:** nova entrada **`perfil`** (`cliente` ou `console`). Com `console`, o app sai com o nome interno do Console (`NomeConsole` ou `Console<NomeTecnico>`), `CADENA_PERFIL=console` na compilação do Rust e `APP_TYPE=tech` no Flutter.
- **Arquivos:** `suporte-vX.Y.Z-console-macos-arm64.dmg` e `-x64.dmg`, nos artefatos `macos-console-<arch>`. O Cliente continua saindo como `-client-macos-<arch>.dmg`.
- **Assinatura:** só a local (ad-hoc), como no Cliente. O Mac pede para liberar na primeira abertura, e o Console do Mac não se atualiza sozinho.
- **Para compilar:** `gh workflow run macos.yml --ref <branch> -f marca=vetor -f versao=X.Y.Z -f numero=N -f perfil=console`.

### Tela Início do painel redesenhada

- **Um pedido só:** `GET /admin/dashboard/resumo?dias=7|30` (`controller/admin/cadena_inicio.go`), repetido a cada minuto. Atendimento segue a regra do B.I.: acesso com técnico, sem os computadores internos.
- **Cabeçalho:**
  - saudação pela hora do dia, a data e o resumo de hoje (atendimentos, técnicos e clientes);
  - "Atualizado às …", com o botão de atualizar;
  - a escolha **7 dias / 30 dias**, que vale para o gráfico, o ranking e os clientes e fica lembrada no navegador.
- **Quatro indicadores**, cada um levando à tela correspondente:
  - **Atendimentos hoje:** comparados com o mesmo dia da semana passada até a mesma hora (▲/▼), com uma minilinha do período.
  - **Em andamento agora:** os acessos abertos, com os técnicos conectados e um ponto "ao vivo".
  - **Computadores online:** "X de Y", com uma barra de porcentagem.
  - **Tempo atendendo hoje:** as horas, os técnicos e os clientes, com uma minilinha das horas.
- **Atendimentos por dia:** barras com o dia de hoje destacado, a linha tracejada da média e a linha dos computadores novos. A dica mostra as horas e quantos técnicos atenderam.
- **Técnicos:** ranking com medalhas para os 3 primeiros, barra, horas e clientes. Um clique abre o B.I. já filtrado pelo técnico e pelo período.
- **Últimos atendimentos:** técnico → cliente, quando, empresa, tipo e duração (ou "em andamento"). O botão ▶ assiste à gravação ali mesmo.
- **Horários de pico (30 dias):** mapa dia da semana × hora, com o horário e o dia de mais movimento.
- **Sistema operacional:** mantido.
- **Versão do Cliente:** a porcentagem de computadores na versão mais nova e as versões que ficaram para trás, com quantos estão online.
- **Clientes mais atendidos:** um clique abre o B.I. filtrado pelo cliente.
- **B.I.:** passa a aceitar `?inicio=&fim=&tecnico=&busca=&aba=` na URL.
- **`atualizar_api.ps1`:** gera o `views/home/index.vue` (tela Início + Downloads) em vez de editar o original.
- **Gráficos:** o `MarkLineComponent` foi registrado no ECharts (`hooks/common/echarts.ts`).

### Tela Início do painel: gráficos corrigidos

- **"Última semana" vazio:** o gráfico ia de segunda a domingo pelo número do dia e não mostrava nada quando a semana virava o mês (30/11 a 06/12). Agora é **"Últimos 7 dias"** (hoje e os 6 anteriores).
- **O que ele mostra:**
  - **Antes:** usuários criados e a tabela `peer`, que fica vazia. As duas séries eram empilhadas (somadas).
  - **Agora:** **atendimentos** (mesma regra do B.I., sem os computadores internos) e **computadores novos** por dia, em linhas separadas.
  - O eixo mostra o dia da semana e a data; a dica, a data por extenso.
- **"Sistema operacional":**
  - **Antes:** com 16 sistemas, a legenda ficava por cima da rosca, os nomes saíam cortados e a borda branca riscava o modo escuro.
  - **Agora:**
    - os 7 sistemas mais usados, e o resto em "Outros" (a dica de "Outros" lista cada um);
    - o total no meio;
    - a legenda à direita, com a quantidade;
    - a legenda vai para baixo quando o quadro é estreito (celular).
- **Gráficos em "loading" para sempre:** quando os dados chegavam antes do gráfico ter tamanho (página recarregada), eles eram descartados (`hooks/common/echarts.ts`). Agora ficam guardados até o gráfico existir.
- Os números dos cartões ficam brancos também no modo escuro, e foi tirado o quadro duplicado em volta dos gráficos.

### B.I. de atendimentos (painel)

- **Pedido:** saber quanto cada técnico atendeu e quantos acessos fez, num relatório sintético e num detalhado.
- **Regras, aprovadas em 30/11:**
  - atendimento é acesso com técnico; os acessos sem técnico contam como "sem conexão";
  - os computadores marcados como **internos** ficam fora;
  - as horas são o tempo com o acesso aberto, só dos acessos encerrados; os sem fim aparecem como "em aberto";
  - os acessos com menos de 1 minuto contam, e também aparecem num indicador próprio.
- **Conta do técnico no acesso:**
  - **Acessos novos:** o `audit.user_id` passa a ser gravado quando o Cliente informa o técnico. A conta é a que entrou por último naquele PC antes do acesso; se não houver, vale o nome igual ao de uma conta.
  - **Acessos antigos:** a mesma regra é aplicada na hora do relatório, sem alterar o banco (`backend/app/cadenabi`).
- **Computador interno:** a coluna nova `device.interno` aparece em Dispositivos como a etiqueta "Interno", e a edição tem a chave "Computador interno". Serve para os PCs da equipe e as máquinas de teste.
- **Tela "B.I. de atendimentos"** (menu, logo abaixo de Início), com filtros de período (atalhos Hoje, 7 dias, 30 dias, Este mês e Mês passado), técnico, empresa e cliente:
  - **Sintético:**
    - 10 indicadores: atendimentos, técnicos ativos, clientes, horas, duração típica (mediana), acessos curtos, em aberto, sem conexão, transferências e gravações.
    - Tabela por técnico, com todas as contas, inclusive as que não atenderam. Um clique na linha abre o detalhado daquele técnico.
    - Gráfico de atendimentos por dia (as horas aparecem na dica) e mapa dia da semana × hora.
    - Tabelas dos clientes mais atendidos e por empresa.
    - CSV de cada tabela.
  - **Detalhado:** um acesso por linha (início, duração, técnico e PC, cliente, empresa, tipo, transferências, gravação com o botão Assistir, nota e IP), paginado, com CSV de tudo.
  - Gravações e transferências são contadas uma vez só, mesmo quando dois acessos ao mesmo cliente se sobrepõem.
  - O auditor também vê o B.I. (só leitura).
- **API:** `GET /admin/bi/resumo` e `GET /admin/bi/acessos` (`controller/admin/cadena_bi.go`).
- **Teste com uma cópia do banco de produção** (`migrate-db` para um SQLite descartável):
  - Os números bateram com a varredura: 226 atendimentos em novembro, 81 clientes e 73 h. Gravações e transferências ficaram dentro do total real.
  - Marcar a VM de teste como interna tirou os 41 acessos dela.
  - Um acesso novo simulado foi ligado à conta certa.
  - O vídeo toca pelo B.I.

### FTP padrão das gravações para todos os técnicos (painel)

- **Pedido:** configurar o FTP técnico por técnico dá trabalho quando todos usam o mesmo. Por isso, o painel ganhou um FTP padrão que vale para todos, e a configuração individual continua valendo como exceção.
- **Regra (`backend/app/cadenaftp`):** vale a configuração própria do usuário. Sem ela, vale o FTP padrão. Sem os dois, o técnico configura no programa. O `/api/cadena/ftp` também devolve `origem` (`usuario` ou `padrao`).
- **Painel:**
  - **Usuários:** botão "FTP padrão" com o interruptor "Usar um FTP padrão para todos" e os mesmos campos do cadastro. A senha não volta para a tela, e em branco mantém a atual.
  - **Lista:** nova coluna "FTP", com "Próprio" ou "Padrão".
  - **Cadastro:** o interruptor passou a se chamar "Configuração própria para este usuário".
- **API:** o padrão fica em `system_settings` (chaves `cadena_ftp_padrao_*`), sem coluna nova. As rotas são `GET /admin/ftp/padrao` e `POST /admin/ftp/padrao/save`. Cada gravação fica no registro de ações como "Alterou o FTP padrão das gravações", sem a senha.
- **Técnico e Console:** nada muda. O programa já busca o `/api/cadena/ftp`, e o Console das 09:50 de 30/11 serve.
- **Testado numa API descartável:**
  - sem padrão, nada é definido;
  - padrão incompleto é recusado;
  - com padrão, o técnico recebe os dados;
  - a configuração própria vence o padrão;
  - senha em branco mantém a atual;
  - desligar volta a `gerenciado: false`.
  - A tela também foi testada no navegador.

### FTP das gravações definido no cadastro do usuário (painel)

- **Pedido:** configurar o FTP de cada técnico pelo painel, para garantir que todos fiquem com a configuração certa e para facilitar a gestão.
- **Painel (Usuários > Editar):** seção nova "Envio das gravações (FTP)", com o interruptor "Definir o FTP pelo painel" e os campos endereço externo, endereço na rede local (opcional), usuário, senha e pasta (padrão `/gravacoes`).
  - A senha só é enviada ao servidor. A lista de usuários diz apenas se há senha (`ftp_tem_senha`). Senha em branco na edição mantém a atual.
  - Ligar sem endereço, usuário ou senha dá o aviso `FtpIncompleto`.
  - O registro de ações do painel já esconde qualquer campo com "senha" no nome.
  - A seção não aparece para auditor.
- **API:** colunas `user.ftp_ativo`, `ftp_servidor`, `ftp_servidor_local`, `ftp_usuario`, `ftp_senha` e `ftp_pasta`, criadas pelo `sync` do `atualizar_api.ps1`. O endereço novo `POST /api/cadena/ftp` usa o token do técnico e devolve `{gerenciado: false}` ou os dados completos.
- **Técnico e Console (`cadena_ftp.rs`):** o programa busca o FTP no painel ao entrar na conta, a cada atualização dos dados do usuário (ao abrir o programa), ao abrir a tela do FTP e a cada 10 minutos.
  - Com o FTP definido no painel, o programa grava o `vetor-ftp.txt` com a linha `origem=painel` e envia as gravações pendentes.
  - **Tela local:** com a configuração vinda do painel, os campos, o interruptor, o Salvar e o Desligar ficam travados, com o aviso "Definido pelo painel". O Testar conexão continua disponível.
  - Se o painel deixar de definir, o arquivo que veio dele é apagado e a tela local volta a valer. Sem rede, sem conta ou com a API antiga (404), nada muda.
- Testado numa API descartável (SQLite, porta 21144): ligar sem senha recusa, ligar completo entrega os dados ao técnico, editar sem senha mantém a atual e desligar devolve `gerenciado: false`. O formulário do painel foi testado no navegador.

### Técnico e Console: chat flutuante e escolha do modo nas Configurações

- **Pedido:** o painel na lateral tirava espaço da tela remota, e faltava uma opção para o chat abrir direto em janela separada.
- **Chat flutuante (novo modo padrão):** um quadro por cima da tela remota, dentro da janela do acesso.
  - Para mover, arraste o cabeçalho. Para mudar o tamanho, arraste as bordas ou os cantos (mínimo de 280 × 260 px). O quadro não sai da área do acesso. O programa lembra a posição e o tamanho (`cadena-chat-flutuante`).
  - **Minimizar** vira um botão pequeno com o nome do cliente. Quando chega mensagem, ele mostra a quantidade e a última mensagem, com borda de destaque. Mensagem do cliente não abre o quadro minimizado. Clicar no botão abre o chat.
  - Com o mouse fora do quadro e o campo sem foco, ele fica transparente (60%), e dá para ver a tela por baixo. Com o mouse em cima ou durante a digitação, ele volta ao normal.
  - Fora do quadro, os cliques vão para a tela remota. O quadro fica numa camada própria em volta da tela remota, não no overlay do RustDesk que causava a tela branca.
- **Menu "Onde mostrar o chat" no cabeçalho:** flutuante, encaixado na lateral ou janela separada. A troca vale só para aquele acesso.
  - Na janela separada, o botão "Voltar para dentro da janela do acesso" usa o modo das Configurações. Se o padrão for a janela separada, ele volta como flutuante.
  - Abrir a janela separada não muda mais o padrão para todos os acessos.
- **Configurações > Geral > Interface e abas:**
  - "O chat com o cliente abre:" define o modo de cada acesso novo: flutuante, janela separada ou lateral (`cadena-chat-modo`).
  - "Chat flutuante fica transparente com o mouse fora dele" vem ligada (`enable-cadena-chat-transparente`).

### Técnico e Console: chat novo, num painel ao lado da tela remota

- **Problema 1:** no Console, com o acesso numa aba, clicar no chat às vezes deixava a tela remota branca. O chat não abria e o teclado não funcionava. Numa janela separada, funcionava.
  - **Causa:** a janela flutuante do chat do RustDesk é um `OverlayEntry` preso ao `BlockableOverlayState` da `RemotePage`. A página recria esse estado a cada reconstrução (`remote_page.dart`, "Recreate the block state"), e na aba do Console isso acontece o tempo todo.
  - **Efeito:** o chat ficava num overlay que já não existia. A proteção de foco (`middleBlocked`) voltava a falso, e a tela remota tomava o teclado do chat.
- **Problema 2:** quando o técnico fechava o chat e abria de novo, o histórico se perdia. Ele também se perdia ao mover o acesso entre o Console e a janela separada, porque cada janela tem a própria memória.
- **Problema 3:** as mensagens não diziam quem tinha escrito.
- **Correção (`scripts/modelos/cadena_chat.dart`, ligado pelo `2_marca.ps1`):**
  - **Painel à direita da tela remota.** Não é mais uma janela flutuante e não depende do overlay. Ele abre pelo botão Chat da barra ou sozinho quando chega uma mensagem. Nesse segundo caso, o teclado continua na tela remota.
  - **Largura do painel:** ajustável arrastando a borda esquerda, de 260 a 760 px. O programa lembra a largura (opção local `cadena-chat-largura`).
  - **Janela separada:** o botão "Abrir em janela separada" leva o chat para uma janela própria do Windows. Ela pode ser movida para qualquer lugar, inclusive para o outro monitor, e redimensionada livremente.
    - O programa lembra o modo, a posição e o tamanho (`cadena-chat-modo`, `cadena-chat-janela`). Enquanto o modo for janela, o botão Chat e as mensagens do cliente abrem a janela.
    - O botão "Voltar para o painel" devolve o chat ao lado da tela remota.
    - **Como funciona:** cada janela do RustDesk tem a própria memória. A janela do chat pede o envio à janela do acesso (`cadena_chat_enviar`) e recebe dela cada mensagem (`cadena_chat_msg`). As chamadas passam pelo `setMethodHandler` do `multi_window_manager.dart`.
    - **Fim do acesso:** quando o acesso termina, a janela mostra "Acesso encerrado" e bloqueia o envio. Se o acesso só mudou de janela (Console ↔ janela separada), ela se fecha.
    - **Reaproveitamento:** fechar a janela só a esconde, para reaproveitar depois, como o RustDesk faz com as janelas de acesso.
  - **Cabeçalho do painel:** nome do cliente (o apelido do painel, o nome do computador ou o usuário), ID e usuário do Windows.
  - **Mensagens:** cada uma traz o nome de quem escreveu (o operador da conta da API ou o cliente) e a hora. Há separadores de dia ("Hoje", "Ontem", data) e de atendimento ("Atendimentos anteriores" e "Este atendimento"). As mensagens de atendimentos anteriores aparecem esmaecidas.
  - **Campo de texto:** Enter envia e Shift+Enter quebra a linha.
  - **Histórico em disco:** fica em `%APPDATA%\<empresa>\<programa>\cadena_chat\<id>.json`, por computador, com 30 dias e até 400 mensagens. Fechar o painel, reconectar ou mover o acesso de janela não perde mais a conversa.
  - **Teclado:** com o campo do chat em foco, a tela remota só volta a pegar o teclado com um clique nela (`_windowsCanFocusRemoteInput`).
- No Cliente (janela de aprovação) nada mudou. O chat dele continua o do RustDesk.

## 1.1.5 (número interno 20)

Compilada em 25/11/2026, **só para Windows de 64 bits**, sem x86 e sem APKs. A release entregue (`publicar\v1.1.5`) leva:
- `suporte-v1.1.5-client-x64.msi`, para o site do MitryusWeb (`/MITRYUSWEB/SUPORTE/`);
- `suporte-v1.1.5-console-x64.exe`, o instalador do Console Técnico, com a correção do teclado abaixo;
- `versao.json`, com as chaves `suportevetorsistemas-msi` e `consoletecnicovetorsistemas` (arquivo e SHA-256), e o `versao.assinado`.

O MSI e o Console foram compilados separadamente (perfil por perfil, sem o `8_compilar_perfis.ps1`), e a pasta foi montada sem o `9_publicar.ps1`, que levaria também o `.exe` e os portáteis do Cliente e os APKs da 1.1.4. Os dois arquivos são os mesmos que foram testados: MSI `0ee6e0e0…`, Console `a8e45fb1…`.

### Cliente: uma janela só, mesmo chamado várias vezes

- **Problema:** cada vez que o Cliente era aberto sem parâmetros (atalho, ou o ERP chamando o `.exe`), abria **mais um processo e mais uma janela**. Numa máquina de teste, três pedidos de suporte deixaram três janelas iguais na tela.
- **Causa:** o runner do Windows (`flutter/windows/runner/main.cpp`) procura a instância aberta pelo título da janela igual ao nome interno (`SuporteVetorSistemas`). O Dart troca esse título pelo nome exibido (`Suporte Vetor Sistemas`), então a busca nunca achava a janela.
- **Correção (`2_marca.ps1`):** o `src/flutter.rs` exporta `cadena_nome_exibido_c`, e o `main.cpp` procura também pelo nome exibido. Achando, só mostra e traz para a frente a janela que já existe, como no RustDesk original. Só a janela principal tem exatamente esse título; a de aprovação é `<id> - <nome>`.

### Console: o teclado não fica mais preso no atendimento

- **Problema:** com o atendimento numa aba do Console, depois de conectar, o teclado do técnico só funcionava no Console. Os outros programas não recebiam nenhuma tecla até clicar em "Início" e voltar para a aba do atendimento. Na janela separada, isso não acontecia.
- **Causa:** durante o atendimento, o Console liga um gancho de teclado do Windows (`start_grab_loop`, em `src/keyboard.rs`) que segura as teclas para mandá-las ao cliente. Ele só é desligado quando a tela do atendimento perde o foco. A `RemotePage` fica sabendo disso pelo `DesktopMultiWindow`, que só manda os eventos das janelas separadas. A janela principal é do `window_manager`, então a aba do Console nunca recebia o `onWindowBlur`, e o gancho continuava ligado.
- **Correção (`2_marca.ps1`, troca no `remote_page.dart`):** na janela principal (`kWindowId` nulo, só no Windows), a `RemotePage` registra também um `WindowListener` do `window_manager` (`_CadenaEventosJanelaPrincipal`), que repassa `onWindowBlur`, `onWindowFocus`, `onWindowMinimize` e `onWindowRestore`. Ao sair da janela, o Console solta o teclado. Ao voltar, ele só o pega de novo se o mouse estiver sobre a tela do cliente e a aba for a selecionada.
- Testado em 25/11/2026 com o Console portátil: o teclado funciona nos outros programas com o atendimento aberto numa aba.

### Integração com o Mitryus Fly: roteiro para o agente do `mitryus_app`

- Novo [`integracao/mitryusfly/README.md`](integracao/mitryusfly/README.md): o que o Fly deve implementar para usar o Suporte Vetor no Windows, com o mesmo fluxo do `fSuporteVetorAbrir` (verifica, baixa e instala ou atualiza pelo MSI, lê o ID com `--get-id` e libera com `--vetor-liberar`) e uma implementação de referência em Dart (`SuporteVetorService`). O código não foi compilado: é ponto de partida para o agente do Fly.
- **O chat não muda.** O fluxo roda ao chamar o suporte (`Usuario.chamarSuporteOnline`, depois do `DialogDadosSuporte`), e o ID vai para o chat do PipeFly pelo parâmetro `id_acesso_remoto`, que o portal já aceita.
- **A URL do chat fica como o Fly gera hoje** (`Usuario._montarUrlSuporte`: mesmos parâmetros, ordem e formato). A única mudança é `id_acesso_remoto` no fim, só quando houver ID. O formato dos outros parâmetros do MitryusWeb não deve ser copiado, porque o `terminal` é o que separa os chamados de cada computador.
- Se o Suporte Vetor falhar, o chat abre do mesmo jeito, sem o ID. O LogMeIn das Configurações continua.

### Integração com o MitryusWeb: unit renomeada para `LibSuporteVetor.pas`

- `integracao/mitryusweb/uSuporteVetor.pas` virou **`LibSuporteVetor.pas`**, com os ajustes do projeto do MitryusWeb: função `fSuporteVetorAbrir`, `MCLW901` no `uses` e o site em `https://www.mitryusweb.com.br/MITRYUSWEB/SUPORTE/`. É a versão que vale daqui em diante.
- Ela libera o acesso com `--vetor-liberar`, sem abrir a janela do Cliente. A cópia que estava em uso no ERP ainda abria a janela a cada chamada.
- **Pedido de administrador na frente da tela (25/11/2026):**
  - **Problema:** no Windows 11, ao instalar o Cliente pelo ERP, o pedido do UAC ("Deseja permitir que este aplicativo faça alterações…", do Windows Installer) ficava minimizado, piscando na barra de tarefas. Se o usuário não visse, a instalação ficava parada.
  - **Causa:** o `ExecutarElevado` passava `Application.Handle` como janela dona do `ShellExecuteEx`. No Delphi 2007, essa é uma janela invisível do `TApplication`. Sem uma dona visível em primeiro plano, o Windows não mostra o UAC na frente.
  - **Correção:** a função nova `JanelaDona` devolve o formulário ativo, ou o principal, ou só então o `Application.Handle`, e o `ExecutarElevado` traz essa janela para a frente (`SetForegroundWindow`) antes de pedir. Vale também para a remoção do Cliente antigo instalado pelo `.exe`.
  - Se o usuário trocar de programa durante o download, o Windows ainda pode mandar o pedido para a barra de tarefas. É uma proteção do próprio Windows.

## 1.1.4 (número interno 19)

Compilada em 24/11/2026, completa, pelo `0_nova_versao.ps1 -Versao 1.1.4`, sem `-Publicar`:
- Console e Cliente x64 (`.exe`, `.msi` e portáteis);
- Cliente x86 (`.exe` e portátil);
- APKs arm64 e armv7, com o número do Android em 80;
- `versao.json` assinado.

Foi a primeira versão completa saída da máquina Claudio, já com a pasta de compilação em `compilacao\`.

### Cliente: janela principal no canto superior direito

A janela do Cliente abria no meio da tela, ou onde tinha sido fechada, e cobria o ERP.

- **Agora:** ela abre sempre no **canto superior direito da área de trabalho**, sem cobrir a barra de tarefas. Vale para o monitor onde a janela está, ou para o principal.
- **Ao voltar da bandeja**, ela também vai para o canto superior direito.
  - Antes, voltava para onde estava e podia cobrir uma janela do sistema. Isso acontecia porque outra instância só mostrava de novo a janela escondida (`ShowWindow`), sem passar pelo Dart.
  - Agora, um `WindowListener` em `cadena_cm.dart` reposiciona a janela no evento `show` do `window_manager`.
- **Se o usuário arrastar a janela**, ela volta da bandeja onde ele a deixou.
  - Isso vale só enquanto o programa estiver aberto: quando ele é aberto de novo, volta a valer o canto.
  - O evento `moved` só chega no fim de um arraste (`WM_EXITSIZEMOVE`). O `SetWindowPos` do próprio programa não o dispara.
- A janela de aprovação continua abrindo ao lado da principal. Como à direita não há espaço, ela vai para a esquerda.
- **Como funciona:**
  - o `main.dart` chama `cadenaPrincipalNoCanto()` (`scripts/modelos/cadena_cm.dart`) logo depois do `restoreWindowPosition`;
  - a função chama o Rust pela chave `cadena-principal-canto` do `main_set_common`, que posiciona a janela com `SetWindowPos` em pixels reais, como já é feito com a janela de aprovação.
- Só no Cliente e só no Windows. O Técnico e o Console continuam como estavam.

## 1.1.3 (número interno 18)

Compilada em 24/11/2026, primeiro só para Windows de 64 bits: Console, Cliente (`.exe` e `.msi`) e portáteis. Faltavam a distro WSL (`1_criar_wsl.ps1`) e as ferramentas de 32 bits (`x86_ferramentas.ps1`) na máquina de compilação nova. A versão do MSI é `1.1.3.<revisão>`, e a unit do MitryusWeb a considera igual à `1.1.3` do `versao.json`.

No mesmo dia, depois de montar os dois ambientes, a 1.1.3 foi **completada sem subir o número 18**:
- os APKs arm64 e armv7, pelo `android/compilar_todos.sh`, com o número do Android em 79;
- o Cliente x86 (`.exe` e portátil), pelo `x86_compilar.ps1`;
- o `9_publicar.ps1 -SemCompilar`, que refez o `versao.json` com os arquivos novos.

O código usado ainda era o da 1.1.3, sem a mudança da janela no canto, que é da 1.1.4.

### Cliente: `--vetor-liberar`, liberação sem abrir a janela

Até a 1.1.2, o ERP só conseguia liberar o acesso abrindo a janela do Cliente, que cobria a tela do ERP.

- **Comando novo:** `SuporteVetorSistemas.exe --vetor-liberar`. Ele libera o acesso por **10 minutos** sem abrir janela nenhuma, e o Cliente continua na bandeja.
  - Grava a mesma opção que a janela grava (`cadena-liberado-ate`) nas opções do serviço, via IPC, sem administrador.
  - Responde no stdout com a hora do fechamento (segundos desde 1970). Saída vazia quer dizer que não liberou, por exemplo com o serviço parado.
  - Só vale no Cliente (incoming-only). No Técnico e no Console, não faz nada.
- Quando o técnico conecta, aparece só a **janela de aprovação**, com o botão Aceitar. O clique do cliente continua obrigatório.
- **Onde fica:** no `2_marca.ps1`, uma troca no `src/core_main.rs`, ao lado do `--get-id`.

### Integração com o MitryusWeb (Delphi 2007)

- **Pasta nova [`integracao/mitryusweb`](integracao/mitryusweb):** a unit `uSuporteVetor.pas` faz o botão "Suporte remoto" do ERP. Ela:
  1. confere se o Cliente está instalado e em que versão, pelo UpgradeCode do MSI;
  2. compara com o `versao.json` do site do MitryusWeb;
  3. baixa o MSI, confere o SHA-256 e instala ou atualiza;
  4. lê o ID com `--get-id`;
  5. libera o acesso com `--vetor-liberar`.
- **No site**, a cada versão: o `.msi` e o `versao.json` da pasta `publicar\vX.Y.Z`.
- O `.gitattributes` faz o checkout dos `.pas` em Windows-1252, que é o que o Delphi 2007 lê.

## 1.1.2 (número interno 17)

Junta tudo o que está na 1.1.1 abaixo e acrescenta o MSI do Cliente.

### Cliente também em MSI

O provedor onde ficam os instaladores para o ERP baixar não aceita `.exe`. Por isso, o Cliente também sai como **`suporte-vX.Y.Z-client-x64.msi`**.

- **Script novo `scripts/6_msi_cliente.ps1`**, chamado pelo `8_compilar_perfis.ps1` logo depois do Cliente. Ele usa o projeto WiX v4 do próprio RustDesk (`res/msi`) sobre a pasta compilada do Cliente:
  1. copia a pasta `Release` para `<Raiz>\msi-cliente`, renomeia `rustdesk.exe` para o nome interno (`SuporteVetorSistemas.exe`) e inclui o certificado **público** da marca (`cadena-editor.cer`);
  2. roda o `preprocess.py` com `--app-name`, `-v <versão>`, `-m <empresa>`, `-c` e `--conn-type incoming`;
  3. aplica as mudanças da Vetor no projeto:
     - **sem o assistente nem o acordo de licença** do RustDesk, que é em inglês: tira o `ui:WixUI` e a `InstallUISequence`. A instalação mostra só o progresso e o pedido de administrador;
     - **certificado da marca como confiável:** as ações `CadenaCertificadoRoot` e `CadenaCertificadoEditor` rodam `certutil -addstore` em Root e TrustedPublisher, como sistema, logo depois de `InstallFiles`. Falha não interrompe a instalação. É o mesmo que o `install_me` do `.exe` faz;
     - os links de "Adicionar/Remover programas" apontam para o código-fonte (oferta da AGPL);
  4. `nuget restore` e `msbuild` (o NuGet é baixado para `<Raiz>\ferramentas\nuget`, e o WiX vem pelo NuGet), assina o `.msi` e devolve o `res/msi` ao original (`git checkout` + `git clean`).
- **O que já vem do projeto do RustDesk:**
  - serviço do Windows criado e iniciado;
  - regras de firewall;
  - atalhos no Menu Iniciar e na Área de Trabalho, mais o da bandeja na inicialização;
  - **nenhuma impressora**: ela só é instalada com `PRINTER=1`.
- **`9_publicar.ps1`:** põe o MSI na pasta da versão e no `versao.json`, na chave `<nome>-msi`, com o SHA-256. O `configuracao.ps1` ganhou o tipo `msi` no `Nome-Arquivo`.
- **Instalação pelo ERP, sem tela:** `msiexec /i suporte-vX.Y.Z-client-x64.msi /qn`. Só aparece o pedido de administrador do Windows.
- **Limitações:**
  - o MSI **se recusa a instalar** onde o Cliente foi instalado pelo `.exe` (`BlockSelfInstalledApp` do RustDesk). Nessas máquinas, desinstale o Cliente uma vez antes;
  - em "Adicionar/Remover programas" e nos atalhos, o nome aparece sem espaços (`SuporteVetorSistemas`), porque o projeto usa o nome interno;
  - o Console Técnico continua só em `.exe`. O MSI do RustDesk ainda não trata programas "só acessa".

## 1.1.1 (em teste, número interno 16)

### Técnico e Console Técnico: acesso só pelo ID que o cliente informa

O técnico não escolhe mais computador numa lista. O cliente chama o suporte e informa o ID, e o técnico digita o ID na barra de cima e clica em Conectar.

- A lateral **perdeu as seções Clientes, Recentes e Favoritos**. Ficaram Configurações, o cartão da conta com o status dos servidores e a versão.
- A barra de cima ficou com o campo do ID, o Conectar, os outros modos (transferir arquivo, terminal etc.) e o estilo visual. **Saíram** a busca, a ordenação, a troca entre cartões e lista e o botão de atualizar a lista.
- A área central mostra a orientação "Acesso a pedido do cliente", em 3 passos, no lugar da lista de computadores.
- Tudo depende da constante `cadenaSoPorId` em `scripts/modelos/cadena_inicio.dart`. Com `false`, volta o visual com a lista. No `scripts/2_marca.ps1`, a área central usa o widget novo `CadenaSoId` quando a constante está ligada.
- O painel da API não mudou: empresas, apelidos e dispositivos continuam lá.

### Cliente: "só clique" travado (a senha não aparece nem é pedida)

- **Problema visto em 23/11/2026 numa máquina de cliente:**
  - a tela do Cliente mostrava a **senha**;
  - o Console **pedia a senha**;
  - a janela de aprovação aparecia mesmo assim.

  O Cliente estava em "senha **ou** clique", o modo padrão do RustDesk. Nele, **quem tem a senha entra sem o clique do cliente**.
- **Causa:** o `approve-mode = click` era um **padrão** (`default-settings`) do perfil do Cliente. O RustDesk lê as opções na ordem trava → opção gravada na máquina → padrão (`Config::get_option`/`get_or`). Uma opção já gravada nessa máquina, por uma instalação anterior ou pelas Configurações, venceu o padrão.
- **Correção:** o `approve-mode = click` virou **trava** (`override-settings`) no Cliente, em `2_marca.ps1`, na função `cadena_perfil`. Agora vale em qualquer máquina, mesmo com configuração antiga, e fica bloqueado nas Configurações > Segurança.
- **Decisão:** a senha aleatória do RustDesk **não** substitui a liberação de 10 minutos. Nesse modo, quem tem a senha entra sem clique, e a senha só muda depois de **usada** ou ao reiniciar. Um técnico com o ID e a senha poderia entrar dias depois. Ficam o **clique a cada acesso** e a **liberação por tempo**.
- **Máquinas já instaladas:** reinstale o Cliente novo por cima.

### Cliente: liberação do acesso (o ID fixo só aceita conexão com o pedido do cliente)

O ID é fixo, porque é calculado a partir do endereço MAC da placa de rede, e o técnico fica sabendo dele. Para o técnico não conseguir acessar quando quiser, o Cliente passou a **recusar qualquer pedido de conexão fora de uma liberação aberta pelo próprio cliente**. Optamos por não trocar o ID a cada atendimento: isso quebraria o painel, a auditoria e o vínculo com o ERP.

- **Regra:** sem liberação, a conexão é recusada **antes** da janela de aprovação, sem mostrar nada ao cliente. O Console mostra: *"O cliente não liberou o acesso. Peça para ele abrir o Suporte Vetor Sistemas e tente de novo."*
  - Dentro da liberação, nada muda: a janela de aprovação aparece, e o cliente clica em Aceitar.
- **Quem libera:** abrir ou focar a janela do Suporte Vetor, ou o botão **Liberar**. Vale por **10 minutos**.
  - A tela mostra **"Acesso liberado ao suporte · 9:58"** com o botão **Encerrar**, ou "Acesso fechado ao suporte" com o botão **Liberar**.
  - Depois de Encerrar, focar a janela não libera de novo: só o botão Liberar ou abrir a janela outra vez. É o widget `_CadenaLiberacao`, em `scripts/modelos/cadena_cliente.dart`.
- **Durante um atendimento:** novas conexões passam, como a transferência de arquivo aberta no meio do acesso (`AUTHED_CONNS` não vazio).
- **Fim de cada atendimento autorizado:** a liberação vai para "agora + 10 min", para reconectar ou reiniciar o computador (`on_close`).
- **Proteção:** uma liberação com prazo maior que 30 minutos é ignorada, então nem uma opção adulterada deixa o acesso aberto.
- **Onde fica:**
  - a opção `cadena-liberado-ate` (hora do fechamento, em segundos desde 1970) é gravada nas opções do **serviço** pela janela, via IPC, sem precisar de administrador. Vale para o instalado e sobrevive a um reinício dentro do prazo;
  - o portão está em `src/server/connection.rs`, logo depois da lista de IDs permitidos (`check_id_whitelist`) e **antes** da reconexão rápida ("sessão recente"), que também fica bloqueada;
  - tudo isso entra pelo `2_marca.ps1` (`cadena_liberado`, `cadena_estender_liberacao`) e só vale no Cliente (incoming-only).
- **Pendente:** um alerta na API para tentativas fora da liberação. Exige mudar o `cadena-api.patch` e instalar na Máquina B.
- O comando `--vetor-liberar`, para o ERP liberar sem abrir a janela, veio na 1.1.3.

### Instalador sem escolhas para o usuário final

- A tela de instalação, do Cliente e do Console, ficou só com o título, a frase "O Suporte Vetor Sistemas será instalado neste computador." e os botões **Cancelar** e **Instalar**.
- **Saíram:**
  - o caminho e o "Alterar Caminho": instala sempre na pasta padrão, `C:\Program Files\<nome>`;
  - as opções de atalho, que agora são **sempre criados** no Menu Iniciar e na Área de Trabalho;
  - a **impressora remota**, que **nunca** é instalada. Ela apareceria na lista de impressoras do cliente e leva documentos para o técnico;
  - o aviso e o link do acordo de licença do RustDesk;
  - o botão "Executar sem instalar".
- No `2_marca.ps1`, uma troca substitui o `build` do `install_page.dart` e fixa os argumentos da instalação em `startmenu desktopicon`.

### Cliente: sem o "Sair" duplicado

- O Cliente **instalado** mostrava, além do nosso "Sair", o "Quit" do RustDesk. Ele aparece nos cartões de ajuda quando não há outro cartão. Esse "Quit" foi escondido no Cliente (`kCadenaSairNaTela`).

### Cliente: janela de aprovação com as informações da tela principal, ao lado dela

Quando o técnico pede acesso, o Cliente mostra duas janelas: a principal e a de aprovação. No RustDesk, elas são processos separados, e o Aceitar/Cancelar só existe na de aprovação. Por isso, elas não foram fundidas: a de aprovação ficou completa e passou a abrir junto da principal.

- **Topo novo na janela de aprovação** (`scripts/modelos/cadena_cm.dart`, widget `CadenaCmMarca`): logo da marca (claro ou escuro, conforme o tema), "Seu ID" com o ID deste computador e o status "Conectado de forma segura · servidores", com a bolinha verde, laranja ou vermelha. Abaixo, continua igual: quem pede o acesso, as permissões, o aviso contra golpe e os botões.
- **Janela mais alta** para caber o topo: `kConnectionManagerWindowSizeClosedChat` e `...OpenChat` passaram de 490 para 600 de altura (`consts.dart`).
- **Abre ao lado da janela principal**, e não mais no canto superior direito da tela:
  - o `main.dart` chama `cadenaCmAoLado()` logo depois de cada `setSizeAlignment` do `showCmWindow`;
  - o Rust (`main_set_common`, chave `cadena-cm-ao-lado`) acha a janela principal pelo título, que é o nome exibido da marca, na classe `FLUTTER_RUNNER_WIN32_WINDOW`, fora do próprio processo, visível e não minimizada;
  - ele põe a aprovação à direita da principal, alinhada pelo topo e com 8 px de espaço. Se não couber, põe à esquerda, sempre dentro da área de trabalho do monitor;
  - sem a principal na tela, a aprovação fica no canto, como no RustDesk.
- **Sem o botão "Chamar Suporte no WhatsApp":** o campo `WhatsApp` da marca da Vetor, que fica fora do repositório, foi esvaziado. O telefone do suporte continua no aviso da janela de aprovação.
  - **Mac:** o build do Mac lê a marca do segredo `CADENA_MARCA_ZIP` do ambiente `vetor`. O segredo foi gravado de novo em 23/11/2026 com a marca sem o WhatsApp: a pasta da marca em `.zip`, com o `marca.psd1` na raiz, em base64. Sempre que a marca mudar, grave o segredo de novo.
- Testado em 23/11/2026 com o Cliente portátil: as duas janelas abrem lado a lado.

### Atualização manual: os programas não procuram versão nova

- **Saiu** a atualização automática própria, `cadena_atualizar` no `updater.rs`, gerado pelo `2_marca.ps1`:
  - o serviço do Cliente baixava o `versao.assinado` das releases do GitHub a cada 3 horas e se reinstalava sozinho;
  - o Console perguntava "Há uma versão nova… Atualizar agora?".
- **Ficou assim:** o `check_update` volta sem fazer nada no cliente personalizado. A verificação original do RustDesk (`api.rustdesk.com`) já era desligada pelo próprio RustDesk no cliente personalizado, inclusive no macOS.
- **Saiu** a ligação da verificação no Técnico/Console (`rendezvous_mediator.rs`), junto com o intervalo de 3 horas.
- **Saiu** a opção "Auto update" das Configurações (`scripts/modelos/cadena_outras_opcoes.dart`).
- O `CADENA_NUMERO`, número interno da compilação, continua. O `9_publicar.ps1` o usa para conferir o fonte.
- **Para atualizar um computador:** rode o instalador novo por cima.
- **Versões até a 1.1.0:** ainda têm a atualização automática pelas releases de `claudiocalixto/suportevetor`. Elas só se atualizariam se uma release com número maior fosse publicada lá, o que não é mais feito. A v1.1.0 continua publicada e é mantida.

### Publicação

- Commit e push **não publicam nada**. O `windows.yml` só roda manualmente. O `macos.yml` roda manualmente ou com push na branch `mac`, e só gera artefatos do Actions. Nenhum workflow cria release.
- Os executáveis passam a ser gerados localmente (`0_nova_versao.ps1`, ou `8_compilar_perfis.ps1` + `9_publicar.ps1 -SemCompilar`) e entregues por fora. O `-Publicar` não é mais usado.

### Outros

- Os links do código-fonte (oferta da AGPL), no rodapé do painel e no `LEIA-ME.txt` do pacote de fonte, apontam para `claudiocalixto/suportevetor-codigo`. Commit `1a5204d`.

## 1.1.0 (número interno 15), 14/11/2026

Versão em produção quando os repositórios foram transferidos para `claudiocalixto`.
