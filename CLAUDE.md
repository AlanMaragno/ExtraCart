# ExtraCart: regras para quem editar o sistema

O sistema inteiro está em `controle_extrajudicial.html`, publicado pelo GitHub Pages a partir da `main`.

## Nunca editar sobre uma cópia antiga
Em 15/12/2026 as "Versões 23 a 25" foram feitas sobre uma cópia anterior a 09/12 e, ao publicar, apagaram a faixa "Conferi os prazos", a agenda do mês, o ícone e o botão Concluir (recuperados no PR #10).

1. Antes de qualquer mudança, baixe o arquivo atual da `main` (não use cópia salva no computador ou em outra conversa).
2. Antes de publicar, compare com a `main`: a diferença deve conter só a sua mudança. Se aparecerem remoções que você não fez, pare.
3. Aumente o número na linha `<!-- versão N -->` do topo do arquivo a cada mudança. A verificação recusa versão menor que a publicada, e o app aberto se atualiza sozinho quando encontra uma versão maior no servidor.
4. `recursos_obrigatorios.txt` lista trechos que não podem sumir. A verificação "Verificar recursos do sistema" no GitHub roda a cada envio e falha se algum sumir. Ao criar um recurso importante, acrescente um trecho dele na lista.
5. Migrações SQL: numere com o próximo número livre (já existem dois 15; a próxima é 19).
