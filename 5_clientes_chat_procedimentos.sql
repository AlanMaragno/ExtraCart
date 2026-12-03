-- ════════════════════════════════════════════════════════════════
-- CONTROLE EXTRAJUDICIAL — ETAPA 3: CLIENTES, CHAT E PROCEDIMENTOS A PARTIR DO CONTROLE DE PRAZOS
-- Pode ser executado de novo sem duplicar nada.
-- ════════════════════════════════════════════════════════════════

-- 1. CLIENTES
create table if not exists public.clientes (
  id          uuid primary key default gen_random_uuid(),
  nome        text not null,
  documento   text,
  telefone    text,
  email       text,
  endereco    text,
  observacoes text,
  created_at  timestamptz not null default now()
);
create unique index if not exists clientes_nome_unico on public.clientes (lower(nome));
alter table public.processos add column if not exists cliente_id uuid references public.clientes(id) on delete set null;
alter table public.prazos    add column if not exists cliente_id uuid references public.clientes(id) on delete set null;

-- 2. CHAT DA EQUIPE
create table if not exists public.mensagens (
  id         uuid primary key default gen_random_uuid(),
  autor_id   uuid not null default auth.uid() references auth.users(id) on delete cascade,
  autor_nome text,
  texto      text not null,
  created_at timestamptz not null default now()
);
create index if not exists mensagens_data_idx on public.mensagens (created_at desc);
create table if not exists public.chat_leitura (
  perfil_id uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  lido_em   timestamptz not null default now()
);

alter table public.clientes     enable row level security;
alter table public.mensagens    enable row level security;
alter table public.chat_leitura enable row level security;
revoke all on public.clientes, public.mensagens, public.chat_leitura from anon;
grant select, insert, update, delete on public.clientes, public.mensagens, public.chat_leitura to authenticated;

drop policy if exists equipe_clientes on public.clientes;
drop policy if exists chat_ler on public.mensagens;
drop policy if exists chat_enviar on public.mensagens;
drop policy if exists chat_apagar on public.mensagens;
drop policy if exists chat_leitura_propria on public.chat_leitura;
create policy equipe_clientes on public.clientes  for all    to authenticated using (public.is_membro()) with check (public.is_membro());
create policy chat_ler        on public.mensagens for select to authenticated using (public.is_membro());
create policy chat_enviar     on public.mensagens for insert to authenticated with check (public.is_membro() and autor_id = auth.uid());
create policy chat_apagar     on public.mensagens for delete to authenticated using (autor_id = auth.uid());
create policy chat_leitura_propria on public.chat_leitura for all to authenticated using (perfil_id = auth.uid()) with check (perfil_id = auth.uid() and public.is_membro());

-- 3. MODELOS DE ETAPAS (mesmos checklists do sistema)
drop table if exists modelo_etapas;
create temp table modelo_etapas (tipo text, numero int, descricao text, prazo_referencia text);
insert into modelo_etapas (tipo, numero, descricao, prazo_referencia) values
('Incorporação de Condomínio',1,'Análise da matrícula e situação dominial do terreno','—'),
('Incorporação de Condomínio',2,'Elaboração do requerimento (art. 1.071, I, CN-CGJFE/SC) com qualificação completa do incorporador','—'),
('Incorporação de Condomínio',3,'Documentos de representação da pessoa jurídica incorporadora (certidão Junta Comercial/QSA — máx. 90 dias)','Se PJ'),
('Incorporação de Condomínio',4,'Procuração comum (se incorporador representado por procurador)','Se aplicável'),
('Incorporação de Condomínio',5,'Procuração para fins do art. 31, §1°, Lei 4.591/64 (se incorporador ≠ proprietário)','Se aplicável'),
('Incorporação de Condomínio',6,'Certidões de inteiro teor das matrículas/transcrições dos últimos 20 anos (histórico dominial)','Validade: referência protocolo'),
('Incorporação de Condomínio',7,'Certidões do imóvel: débitos municipais, ônus reais, ações reais e reipersecutórias','Validade: 180 dias'),
('Incorporação de Condomínio',8,'Certidões pessoais do incorporador e proprietário: federal, estadual, municipal, protestos, cíveis, criminais, trabalhistas','Validade: 180 dias'),
('Incorporação de Condomínio',9,'Quadros ABNT NBR 12.721:2006 (memorial descritivo, cálculo de áreas, custo global) com ART/RRT','Assinados pelo RT e proprietário'),
('Incorporação de Condomínio',10,'Instrumento descritivo do empreendimento — divisão em frações ideais autônomas (art. 32, "i", Lei 4.591/64)','Assinado incorporador + RT'),
('Incorporação de Condomínio',11,'Projeto arquitetônico aprovado pela Prefeitura com ART/RRT — assinado pelo incorporador, proprietário e RT','Alvará vigente'),
('Incorporação de Condomínio',12,'Declaração acerca do prazo de carência (art. 32, "n", Lei 4.591/64) — ou renúncia expressa','—'),
('Incorporação de Condomínio',13,'Plantas elucidativas das vagas de garagem com declaração de localização, número e qualidade das vagas','Se houver garagem'),
('Incorporação de Condomínio',14,'Declaração da parcela do preço em caso de permuta (art. 39, Lei 4.591/64)','Se terreno permutado'),
('Incorporação de Condomínio',15,'Requerimento de constituição do patrimônio de afetação (art. 31-B, Lei 4.591/64)','Se aplicável'),
('Incorporação de Condomínio',16,'Alvará de construção com prazo de validade vigente','—'),
('Incorporação de Condomínio',17,'Minuta da convenção de condomínio (art. 32, "j", Lei 4.591/64) ou convenção já registrada','—'),
('Incorporação de Condomínio',18,'Verificar unidades negociadas em permuta — identidade com matrícula; escritura de retificação se necessário','Se aplicável'),
('Incorporação de Condomínio',19,'Licença ambiental válida (Resolução Consema 250/2024)','—'),
('Incorporação de Condomínio',20,'Protocolo no Registro de Imóveis (via RI Digital ou físico)','Dia 0'),
('Incorporação de Condomínio',21,'Exame pelo registrador e cálculo dos emolumentos','≤ 30 dias'),
('Incorporação de Condomínio',22,'Pagamento dos emolumentos','—'),
('Incorporação de Condomínio',23,'Averbação do patrimônio de afetação na matrícula (se requerida)','Se aplicável'),
('Incorporação de Condomínio',24,'Registro da incorporação — averbação na matrícula','—'),
('Incorporação de Condomínio',25,'Obtenção das certidões pós-registro','—'),
('Incorporação de Condomínio',26,'Atualização das certidões vencidas se incorporação não concretizada em 180 dias (art. 33, Lei 4.591/64)','A cada 180 dias'),
('Incorporação de Condomínio',27,'Comunicação ao cliente e entrega das certidões','—'),
('Adjudicação Compulsória Extrajudicial',1,'Análise da matrícula, cadeia dominial e instrumento contratual (sem cláusula de arrependimento)','—'),
('Adjudicação Compulsória Extrajudicial',2,'Elaboração do requerimento inicial (art. 319 CPC c/c art. 216-B LRP) assinado por advogado constituído','—'),
('Adjudicação Compulsória Extrajudicial',3,'Procuração com poderes específicos para adjudicação compulsória com indicação do imóvel','—'),
('Adjudicação Compulsória Extrajudicial',4,'Documentos de representação jurídica (se requerente ou requerido for PJ)','Se aplicável'),
('Adjudicação Compulsória Extrajudicial',5,'Instrumento de promessa de compra e venda / permuta / cessão sem cláusula de arrependimento com firmas reconhecidas','—'),
('Adjudicação Compulsória Extrajudicial',6,'Prova de pagamento integral do preço ou cumprimento da contraprestação','—'),
('Adjudicação Compulsória Extrajudicial',7,'Documentos cadastrais: espelho cadastral (urbano) ou CCIR + CND/ITR + CAR (rural)','—'),
('Adjudicação Compulsória Extrajudicial',8,'Ata notarial lavrada pelo Tabelião (art. 216-B, III, LRP c/c art. 440-G CNN/CN/CNJ-Extra)','—'),
('Adjudicação Compulsória Extrajudicial',9,'Certidões dos distribuidores forenses (inexistência de litígio envolvendo o contrato)','—'),
('Adjudicação Compulsória Extrajudicial',10,'Protocolo no Registro de Imóveis','Dia 0'),
('Adjudicação Compulsória Extrajudicial',11,'Notificação do requerido para manifestação','Prazo: 15 dias úteis'),
('Adjudicação Compulsória Extrajudicial',12,'Aguardo do prazo de manifestação do requerido','15 dias úteis'),
('Adjudicação Compulsória Extrajudicial',13,'Exame pelo registrador / qualificação','—'),
('Adjudicação Compulsória Extrajudicial',14,'Nota de exigência (se houver) — cumprimento pelo requerente','20 dias úteis'),
('Adjudicação Compulsória Extrajudicial',15,'Pagamento do ITBI','Prazo: 5 dias úteis após notificação'),
('Adjudicação Compulsória Extrajudicial',16,'Registro da adjudicação compulsória na matrícula','—'),
('Adjudicação Compulsória Extrajudicial',17,'Comunicação ao cliente e entrega das certidões','—'),
('Alteração de Divisas',1,'Análise das matrículas dos imóveis envolvidos e verificação de ônus, restrições e medidas perimetrais','—'),
('Alteração de Divisas',2,'Verificar modalidade: proprietários distintos (escritura pública) ou mesmo proprietário (requerimento)','—'),
('Alteração de Divisas',3,'Escritura pública de alteração de divisas (proprietários distintos) ou requerimento (mesmo proprietário)','Conforme modalidade'),
('Alteração de Divisas',4,'Documentos de representação de pessoa jurídica (certidão Junta Comercial/QSA)','Se PJ'),
('Alteração de Divisas',5,'Procuração (se representado por procurador)','Se aplicável'),
('Alteração de Divisas',6,'Planta e memorial descritivo com descrição técnica completa dos imóveis e das áreas resultantes','ART/RRT obrigatório'),
('Alteração de Divisas',7,'Aprovação municipal (imóveis urbanos)','Obrigatório para urbano'),
('Alteração de Divisas',8,'Documentos cadastrais: espelho cadastral (urbano) ou CCIR + CND/ITR + CAR (rural)','—'),
('Alteração de Divisas',9,'ART/CREA ou RRT/CAU relativa ao projeto com comprovante de quitação','—'),
('Alteração de Divisas',10,'Verificar existência de construção — se houver, instruir averbação de construção','Se aplicável'),
('Alteração de Divisas',11,'Protocolo no Registro de Imóveis','Dia 0'),
('Alteração de Divisas',12,'Exame pelo registrador','≤ 30 dias'),
('Alteração de Divisas',13,'Nota de exigência (se houver) — cumprimento','—'),
('Alteração de Divisas',14,'Averbação da retificação extrajudicial e nova especialização nas matrículas atingidas','—'),
('Alteração de Divisas',15,'Abertura de novas matrículas (se for o caso)','Se aplicável'),
('Alteração de Divisas',16,'Comunicação ao cliente e entrega das certidões','—'),
('Averbação de Construção',1,'Análise da matrícula e situação da edificação','—'),
('Averbação de Construção',2,'Elaboração do requerimento (art. 13, II, LRP) com declaração do valor real/mercado da construção','—'),
('Averbação de Construção',3,'Documentos de representação de pessoa jurídica (se requerente for PJ)','Se PJ'),
('Averbação de Construção',4,'Procuração (se representado por procurador)','Se aplicável'),
('Averbação de Construção',5,'Certidão de habite-se emitida pela Prefeitura com endereço completo, área e nº de pavimentos','Dispensado em casos do art. 247-A LRP'),
('Averbação de Construção',6,'Documentos cadastrais: espelho cadastral com inscrição imobiliária (urbano) ou CCIR + CND/ITR (rural)','—'),
('Averbação de Construção',7,'Certidão de regularidade fiscal da obra — CND do INSS (art. 47, II, Lei 8.212/1991)','Dispensado para residência unifamiliar ≤ 70m²'),
('Averbação de Construção',8,'Protocolo no Registro de Imóveis','Dia 0'),
('Averbação de Construção',9,'Exame pelo registrador','—'),
('Averbação de Construção',10,'Nota de exigência (se houver) — cumprimento','—'),
('Averbação de Construção',11,'Averbação da construção na matrícula','—'),
('Averbação de Construção',12,'Comunicação ao cliente e entrega das certidões','—'),
('Desdobro',1,'Análise da matrícula — verificar medidas perimetrais e situação da edificação','—'),
('Desdobro',2,'Verificar se imóvel tem medidas perimetrais — se não, retificar previamente (art. 213, II, §7°, LRP)','Se necessário'),
('Desdobro',3,'Elaboração do requerimento (art. 13, II, LRP) com qualificação completa do proprietário','—'),
('Desdobro',4,'Documentos de representação de pessoa jurídica (se requerente for PJ)','Se PJ'),
('Desdobro',5,'Procuração (se representado por procurador)','Se aplicável'),
('Desdobro',6,'Certidão municipal atestando perímetro e destinação urbana do imóvel com inscrição imobiliária','—'),
('Desdobro',7,'Planta e memorial descritivo com aprovação municipal, assinados pelo proprietário e RT','—'),
('Desdobro',8,'Certidão de desdobro emitida pelo Município (art. 1.028, CN-CGJFE/SC) — via urbanizada e dispensa de melhoramentos','Obrigatória'),
('Desdobro',9,'ART/CREA ou RRT/CAU com comprovante de quitação','—'),
('Desdobro',10,'Verificar existência de construção — se houver, instruir averbação concomitante','Se aplicável'),
('Desdobro',11,'Protocolo no Registro de Imóveis','Dia 0'),
('Desdobro',12,'Inserção das coordenadas no SIG-RI pelo RT após prenotação (art. 343-G, Provimento 149/2023 CNJ)','Após protocolo'),
('Desdobro',13,'Exame pelo registrador','—'),
('Desdobro',14,'Nota de exigência (se houver) — cumprimento','—'),
('Desdobro',15,'Averbação do desdobro e abertura das novas matrículas','—'),
('Desdobro',16,'Comunicação ao cliente e entrega das certidões','—'),
('Instituição de Condomínio',1,'Análise da matrícula e verificação do registro de incorporação prévia','—'),
('Instituição de Condomínio',2,'Instrução da averbação da construção/edificação (obrigatória previamente ou concomitantemente)','Obrigatório'),
('Instituição de Condomínio',3,'Elaboração do requerimento de registro da instituição com qualificação completa do instituidor','—'),
('Instituição de Condomínio',4,'Documentos de representação de pessoa jurídica (certidão Junta Comercial/QSA)','Se PJ'),
('Instituição de Condomínio',5,'Procuração (se instituidor representado por procurador)','Se aplicável'),
('Instituição de Condomínio',6,'Declaração de imutabilidade do registro de incorporação — assinada pelo instituidor e RT','Se respeita exatamente a incorporação'),
('Instituição de Condomínio',7,'Convenção de condomínio (se não registrada com a incorporação) com requisitos dos arts. 1.332 e ss. do CC','Se ainda não registrada'),
('Instituição de Condomínio',8,'Licença ambiental válida — LAO (Licença Ambiental de Operação) se licenciamento trifásico','—'),
('Instituição de Condomínio',9,'Certidão municipal de inscrição imobiliária de cada unidade autônoma ou declaração de ausência de cadastro','—'),
('Instituição de Condomínio',10,'Protocolo no Registro de Imóveis','Dia 0'),
('Instituição de Condomínio',11,'Exame pelo registrador e cálculo dos emolumentos','—'),
('Instituição de Condomínio',12,'Pagamento dos emolumentos','—'),
('Instituição de Condomínio',13,'Registro da instituição do condomínio','—'),
('Instituição de Condomínio',14,'Abertura das matrículas das unidades autônomas','—'),
('Instituição de Condomínio',15,'Registro da convenção de condomínio (se não registrada com a incorporação)','Se aplicável'),
('Instituição de Condomínio',16,'Extinção do patrimônio de afetação (se houver) — Provimento 14/2025 CN/SC','Se aplicável'),
('Instituição de Condomínio',17,'Comunicação ao cliente e entrega das certidões','—'),
('Loteamento e Desmembramento',1,'Análise da gleba: matrícula, domínio, ônus, situação urbanística e ambiental','—'),
('Loteamento e Desmembramento',2,'Verificar enquadramento: loteamento (novas vias) ou desmembramento (sem novas vias)','—'),
('Loteamento e Desmembramento',3,'Verificar se é caso de desdobro (sem urbanização) — se sim, usar checklist de Desdobro','—'),
('Loteamento e Desmembramento',4,'Consulta de viabilidade e diretrizes junto à Prefeitura','—'),
('Loteamento e Desmembramento',5,'Elaboração e aprovação do projeto urbanístico pelo Município','—'),
('Loteamento e Desmembramento',6,'Aprovação ambiental (Resolução Consema 250/2024)','—'),
('Loteamento e Desmembramento',7,'Elaboração do requerimento (art. 1.060, CN-CGJFE/SC) com qualificação do loteador/proprietário e reconhecimento de firmas','—'),
('Loteamento e Desmembramento',8,'Documentos de representação de pessoa jurídica','Se PJ'),
('Loteamento e Desmembramento',9,'Procuração comum (se representado por procurador)','Se aplicável'),
('Loteamento e Desmembramento',10,'Documentos se loteador ≠ proprietário (art. 2°-A, Lei 6.766/79)','Se aplicável'),
('Loteamento e Desmembramento',11,'Histórico dos títulos de propriedade dos últimos 20 anos com certidões de inteiro teor','—'),
('Loteamento e Desmembramento',12,'Certidões do imóvel: débitos municipais, situação jurídica atualizada no RI','Validade: 60 dias'),
('Loteamento e Desmembramento',13,'Certidões pessoais do loteador e proprietário: federal, estadual, municipal, protestos (5 anos), cíveis e penais (10 anos), trabalhistas (10 anos)','Validade: 60 dias'),
('Loteamento e Desmembramento',14,'Memorial descritivo e planta urbanística com aprovação municipal — ART/RRT obrigatório','—'),
('Loteamento e Desmembramento',15,'Instrumento de garantia para execução de obras (hipoteca ou alienação fiduciária) ou comprovante de obras concluídas','—'),
('Loteamento e Desmembramento',16,'Certidão de aprovação e cronograma de execução de obras (art. 18, V, Lei 6.766/79) — validade 180 dias','—'),
('Loteamento e Desmembramento',17,'Exemplar do contrato padrão de promessa de venda/cessão com quadro-resumo (arts. 26 e 26-A, Lei 6.766/79)','—'),
('Loteamento e Desmembramento',18,'Declaração sobre unidades negociadas em permuta (se terreno permutado)','Se aplicável'),
('Loteamento e Desmembramento',19,'Licença ambiental válida (Resolução Consema 250/2024)','—'),
('Loteamento e Desmembramento',20,'Croqui de localização da gleba para publicação de edital','—'),
('Loteamento e Desmembramento',21,'Boletins de Cadastro Imobiliário dos lotes (se abrir matrículas)','Se aplicável'),
('Loteamento e Desmembramento',22,'Protocolo no Registro de Imóveis','Dia 0'),
('Loteamento e Desmembramento',23,'Intimação do Poder Público pelo RI e verificação de complementações','≤ 10 dias'),
('Loteamento e Desmembramento',24,'Manifestação do Poder Público perante o RI','≤ 30 dias'),
('Loteamento e Desmembramento',25,'Exame pelo registrador e eventual nota de exigência','—'),
('Loteamento e Desmembramento',26,'Cumprimento de exigências','30 dias (prorrogável)'),
('Loteamento e Desmembramento',27,'Publicação de edital (art. 19, Lei 6.766/79)','—'),
('Loteamento e Desmembramento',28,'Registro do loteamento/desmembramento','—'),
('Loteamento e Desmembramento',29,'Registro do cronograma de obras e garantia','—'),
('Loteamento e Desmembramento',30,'Inserção das coordenadas no SIG-RI pelo RT (art. 343-G, Provimento 149/2023 CNJ)','Após protocolo'),
('Loteamento e Desmembramento',31,'Comunicação ao cliente e entrega das certidões','—'),
('Parcelamento de Solo Rural',1,'Análise da gleba rural: matrícula, destinação, fração mínima de parcelamento (FMP) e situação no INCRA','—'),
('Parcelamento de Solo Rural',2,'Verificar enquadramento: necessidade de autorização INCRA ou hipótese de dispensa (art. 2°, Decreto 62.504/68)','—'),
('Parcelamento de Solo Rural',3,'Elaboração do requerimento com qualificação completa e reconhecimento de firmas','—'),
('Parcelamento de Solo Rural',4,'Documentos de representação de pessoa jurídica','Se PJ'),
('Parcelamento de Solo Rural',5,'Procuração (se representado por procurador)','Se aplicável'),
('Parcelamento de Solo Rural',6,'Planta e memorial descritivo georreferenciado (SIRGAS 2000) com aprovação INCRA (se necessário)','ART/RRT obrigatório'),
('Parcelamento de Solo Rural',7,'Certificação da poligonal no INCRA (≥ 25 ha: obrigatório; < 25 ha: a partir de 20/11/2025)','Conforme prazo'),
('Parcelamento de Solo Rural',8,'Documentos cadastrais rurais: CCIR, CND/ITR, CAR atualizado','—'),
('Parcelamento de Solo Rural',9,'Verificar existência de construção — se houver, instruir averbação','Se aplicável'),
('Parcelamento de Solo Rural',10,'Protocolo no Registro de Imóveis','Dia 0'),
('Parcelamento de Solo Rural',11,'Inserção das coordenadas no SIG-RI pelo RT (art. 343-G, Provimento 149/2023 CNJ)','Após protocolo'),
('Parcelamento de Solo Rural',12,'Exame pelo registrador','—'),
('Parcelamento de Solo Rural',13,'Nota de exigência (se houver) — cumprimento','—'),
('Parcelamento de Solo Rural',14,'Registro do parcelamento e abertura das novas matrículas','—'),
('Parcelamento de Solo Rural',15,'Comunicação ao cliente e entrega das certidões','—'),
('Usucapião Extrajudicial',1,'Triagem: verificação dos requisitos legais (modalidade, prazo, animus domini, posse mansa e pacífica)','—'),
('Usucapião Extrajudicial',2,'Coleta da documentação do requerente (qualificação completa, estado civil, cônjuge)','—'),
('Usucapião Extrajudicial',3,'Definir modalidade: ordinária (10 anos + justo título + boa-fé), extraordinária (15 anos), constitucional urbana (5 anos), rural (5 anos), familiar (2 anos)','—'),
('Usucapião Extrajudicial',4,'Elaboração do requerimento (art. 319 CPC c/c art. 216-A LRP) assinado por advogado com procuração específica','—'),
('Usucapião Extrajudicial',5,'Procuração com poderes específicos outorgada ao advogado pelo requerente e cônjuge','—'),
('Usucapião Extrajudicial',6,'Documentos de representação jurídica (se requerente for PJ)','Se aplicável'),
('Usucapião Extrajudicial',7,'Ata notarial lavrada pelo Tabelião ou Escrivão de Paz da cidade do imóvel (art. 402, CNN/CN/CNJ-Extra)','Não pode basear-se só em declarações do requerente'),
('Usucapião Extrajudicial',8,'Planta do imóvel assinada pelo RT (firma reconhecida) e por proprietários/confrontantes/ocupantes','—'),
('Usucapião Extrajudicial',9,'Memorial descritivo assinado pelo RT (firma reconhecida) e pelos proprietários/confrontantes/ocupantes','ART/CREA, RRT/CAU ou TRT/CFT + comprovante de quitação'),
('Usucapião Extrajudicial',10,'Documentos comprobatórios das confrontações (certidões de matrícula dos confrontantes ou documentos de posse)','—'),
('Usucapião Extrajudicial',11,'Documentos que demonstrem origem, continuidade e tempo da posse (justo título, IPTU/ITR, contas, fotos, declarações)','—'),
('Usucapião Extrajudicial',12,'Documentos cadastrais: espelho cadastral + inscrição imobiliária (urbano) ou CCIR + CND/ITR + CAR (rural)','—'),
('Usucapião Extrajudicial',13,'Certidões negativas de ações cíveis estaduais e federais (últimos 30 dias)','Comarcas: Biguaçu e domicílio do requerente'),
('Usucapião Extrajudicial',14,'Verificar se há edificação: se regular, instruir averbação de construção; se irregular, requerimento de publicização','Se houver edificação'),
('Usucapião Extrajudicial',15,'Justificativa do óbice à escrituração regular (se imóvel com origem registral — art. 410, §2°, CNN/CN/CNJ-Extra)','Se aplicável'),
('Usucapião Extrajudicial',16,'Imagens de satélite (Google Earth/Maps) e fotos atuais do imóvel (mínimo 3 ângulos)','—'),
('Usucapião Extrajudicial',17,'Verificar ônus sobre o imóvel — se houver, obter manifestação expressa do credor (art. 418, CNN/CN/CNJ-Extra)','Se houver ônus'),
('Usucapião Extrajudicial',18,'Protocolo no Registro de Imóveis','Dia 0'),
('Usucapião Extrajudicial',19,'Notificações pelo RI aos titulares de direitos não assinantes, confrontantes e Fazendas Públicas (União, Estado e Município)','≤ 15 dias úteis'),
('Usucapião Extrajudicial',20,'Prazo de manifestação dos notificados','15 dias'),
('Usucapião Extrajudicial',21,'Manifestação das Fazendas Públicas (art. 412, CNN/CN/CNJ-Extra)','15 dias'),
('Usucapião Extrajudicial',22,'Inserção das coordenadas no SIG-RI pelo RT (art. 343-G, Provimento 149/2023 CNJ)','Após protocolo'),
('Usucapião Extrajudicial',23,'Análise final pelo registrador / qualificação','—'),
('Usucapião Extrajudicial',24,'Nota de exigência (se houver) — cumprimento','20 dias úteis'),
('Usucapião Extrajudicial',25,'Tentativa de conciliação/mediação (se houver impugnação — art. 415, CNN/CN/CNJ-Extra)','Se aplicável'),
('Usucapião Extrajudicial',26,'Registro da usucapião na matrícula (ou abertura de matrícula, se necessário)','—'),
('Usucapião Extrajudicial',27,'Comunicação ao cliente e entrega da certidão','—'),
('Usucapião Judicial',1,'Triagem e análise dos requisitos legais (modalidade, prazo, posse, ausência de outro imóvel)','—'),
('Usucapião Judicial',2,'Definir modalidade: ordinária (CC art. 1.242), extraordinária (CC art. 1.238), constitucional urbana (CF art. 183), rural (CF art. 191), familiar (CC art. 1.240-A)','—'),
('Usucapião Judicial',3,'Coleta de documentação e provas (justo título, IPTU/ITR, contas, fotos, declarações de vizinhos)','—'),
('Usucapião Judicial',4,'Obtenção de certidões: matrícula do imóvel, distribuidor cível estadual e federal','—'),
('Usucapião Judicial',5,'Elaboração da planta e memorial descritivo pelo RT com ART/RRT','—'),
('Usucapião Judicial',6,'Elaboração da petição inicial com todos os requisitos do art. 319 CPC','—'),
('Usucapião Judicial',7,'Distribuição da ação na comarca da situação do imóvel','—'),
('Usucapião Judicial',8,'Citação dos réus (proprietário registral e confrontantes)','—'),
('Usucapião Judicial',9,'Intimação do Ministério Público e das Fazendas Públicas','—'),
('Usucapião Judicial',10,'Prazo de contestação','15 dias (CPC)'),
('Usucapião Judicial',11,'Instrução probatória (audiência, perícia topográfica, testemunhas)','—'),
('Usucapião Judicial',12,'Laudo pericial (se determinado pelo juiz)','—'),
('Usucapião Judicial',13,'Alegações finais','15 dias'),
('Usucapião Judicial',14,'Sentença','—'),
('Usucapião Judicial',15,'Trânsito em julgado (ou acórdão se houver recurso)','—'),
('Usucapião Judicial',16,'Expedição do mandado de registro','—'),
('Usucapião Judicial',17,'Protocolo do mandado no Registro de Imóveis','Dia 0'),
('Usucapião Judicial',18,'Qualificação pelo registrador','≤ 30 dias'),
('Usucapião Judicial',19,'Nota de exigência (se houver) — cumprimento','—'),
('Usucapião Judicial',20,'Registro da usucapião na matrícula (ou abertura de matrícula)','—'),
('Usucapião Judicial',21,'Comunicação ao cliente e entrega da certidão','—'),
('Retificação Administrativa',1,'Análise da matrícula e identificação da discrepância a ser retificada (área, confrontações, descrição)','—'),
('Retificação Administrativa',2,'Definir modalidade: unilateral (art. 213, I, LRP) ou bilateral com anuência dos confrontantes (art. 213, II, LRP)','—'),
('Retificação Administrativa',3,'Elaboração do requerimento com qualificação completa do proprietário e pedido expresso de retificação','—'),
('Retificação Administrativa',4,'Documentos de representação de pessoa jurídica (se requerente for PJ)','Se PJ'),
('Retificação Administrativa',5,'Procuração (se representado por procurador)','Se aplicável'),
('Retificação Administrativa',6,'Elaboração de planta e memorial descritivo pelo RT com descrição técnica completa (SIRGAS 2000)','ART/CREA, RRT/CAU ou TRT/CFT obrigatório'),
('Retificação Administrativa',7,'Coleta de assinaturas dos confrontantes na planta e memorial (com firmas reconhecidas)','Se modalidade bilateral'),
('Retificação Administrativa',8,'Documentos cadastrais: espelho cadastral com inscrição imobiliária (urbano) ou CCIR + CND/ITR + CAR (rural)','—'),
('Retificação Administrativa',9,'Inserção das coordenadas no SIG-RI pelo RT após prenotação','Após protocolo'),
('Retificação Administrativa',10,'Anuência da Fazenda Estadual (SEA) se imóvel urbano — documentos conforme IN SEA 9/2021','Se exigível'),
('Retificação Administrativa',11,'Protocolo no Registro de Imóveis','Dia 0'),
('Retificação Administrativa',12,'Autuação e exame preliminar pelo RI','≤ 5 dias'),
('Retificação Administrativa',13,'Notificação dos confrontantes que não assinaram (se bilateral)','≤ 15 dias após protocolo'),
('Retificação Administrativa',14,'Prazo de manifestação dos confrontantes','15 dias'),
('Retificação Administrativa',15,'Análise final pelo registrador','≤ 15 dias após prazo confrontantes'),
('Retificação Administrativa',16,'Nota de exigência (se houver) — cumprimento pelo requerente','30 dias'),
('Retificação Administrativa',17,'Decisão: deferimento ou suscitação de dúvida ao juiz competente','—'),
('Retificação Administrativa',18,'Averbação da retificação na matrícula','—'),
('Retificação Administrativa',19,'Comunicação ao cliente e entrega da certidão','—'),
('Extremação',1,'Análise da matrícula e situação fundiária — verificar se há sobreposição ou indefinição de limites','—'),
('Extremação',2,'Verificar se é caso de retificação administrativa ou alteração de divisas — definir o procedimento correto','—'),
('Extremação',3,'Elaboração do requerimento com qualificação completa do proprietário','—'),
('Extremação',4,'Documentos de representação de pessoa jurídica','Se PJ'),
('Extremação',5,'Procuração (se representado por procurador)','Se aplicável'),
('Extremação',6,'Levantamento topográfico e elaboração de planta e memorial descritivo pelo RT (SIRGAS 2000)','ART/CREA ou RRT/CAU obrigatório'),
('Extremação',7,'Identificação e anuência expressa dos confrontantes (firmas reconhecidas)','—'),
('Extremação',8,'Aprovação municipal (se imóvel urbano)','Se exigível'),
('Extremação',9,'Documentos cadastrais: espelho cadastral (urbano) ou CCIR + CND/ITR + CAR (rural)','—'),
('Extremação',10,'Instrução do requerimento de extremação com todos os documentos','—'),
('Extremação',11,'Protocolo no Registro de Imóveis','Dia 0'),
('Extremação',12,'Exame pelo registrador','≤ 30 dias'),
('Extremação',13,'Nota de exigência (se houver) — cumprimento','30 dias'),
('Extremação',14,'Averbação/registro da extremação na matrícula','—'),
('Extremação',15,'Comunicação ao cliente e entrega da certidão','—'),
('Escritura de Compra e Venda',1,'Análise da matrícula: verificar cadeia dominial, ônus, gravames, restrições e situação do imóvel','—'),
('Escritura de Compra e Venda',2,'Certidões do imóvel: ônus reais, ações reais e reipersecutórias, débitos municipais','Validade: 30 dias'),
('Escritura de Compra e Venda',3,'Certidões pessoais do vendedor: federal, estadual, municipal, protestos, cíveis, criminais, trabalhistas','Validade: 30 dias'),
('Escritura de Compra e Venda',4,'Verificar estado civil do vendedor — se casado, necessidade de outorga conjugal ou vênia','—'),
('Escritura de Compra e Venda',5,'Documentos de representação de pessoa jurídica (se vendedor ou comprador for PJ)','Se PJ'),
('Escritura de Compra e Venda',6,'Procuração (se representado por procurador)','Se aplicável'),
('Escritura de Compra e Venda',7,'Cálculo e recolhimento do ITBI junto ao Município','—'),
('Escritura de Compra e Venda',8,'Documentos cadastrais: espelho cadastral com inscrição imobiliária (urbano) ou CCIR + CND/ITR + CAR (rural)','—'),
('Escritura de Compra e Venda',9,'Lavratura da escritura pública de compra e venda no Tabelionato de Notas','—'),
('Escritura de Compra e Venda',10,'Assinatura das partes (vendedor, comprador e cônjuges se necessário)','—'),
('Escritura de Compra e Venda',11,'Protocolo no Registro de Imóveis','Dia 0'),
('Escritura de Compra e Venda',12,'Exame pelo registrador','≤ 30 dias'),
('Escritura de Compra e Venda',13,'Nota de exigência (se houver) — cumprimento','30 dias'),
('Escritura de Compra e Venda',14,'Registro da transferência na matrícula','—'),
('Escritura de Compra e Venda',15,'Obtenção das certidões pós-registro','—'),
('Escritura de Compra e Venda',16,'Comunicação ao cliente e entrega das certidões','—'),
('Escritura de Permuta',1,'Análise das matrículas e certidões de todos os imóveis envolvidos na permuta','—'),
('Escritura de Permuta',2,'Certidões dos imóveis: ônus reais, ações reais, débitos municipais','Validade: 30 dias'),
('Escritura de Permuta',3,'Certidões pessoais de todas as partes permutantes','Validade: 30 dias'),
('Escritura de Permuta',4,'Verificar estado civil de todos os permutantes — outorga conjugal se necessário','—'),
('Escritura de Permuta',5,'Documentos de representação de pessoa jurídica (se aplicável)','Se PJ'),
('Escritura de Permuta',6,'Procuração (se representado por procurador)','Se aplicável'),
('Escritura de Permuta',7,'Elaboração da minuta da escritura de permuta — com ou sem torna em dinheiro','—'),
('Escritura de Permuta',8,'Verificar incidência de ITBI (permuta com torna ou imóveis de naturezas distintas)','—'),
('Escritura de Permuta',9,'Recolhimento do ITBI (se devido)','Se aplicável'),
('Escritura de Permuta',10,'Documentos cadastrais de todos os imóveis envolvidos','—'),
('Escritura de Permuta',11,'Lavratura da escritura pública de permuta no Tabelionato de Notas','—'),
('Escritura de Permuta',12,'Assinatura de todas as partes','—'),
('Escritura de Permuta',13,'Protocolo no Registro de Imóveis','Dia 0'),
('Escritura de Permuta',14,'Exame pelo registrador','≤ 30 dias'),
('Escritura de Permuta',15,'Nota de exigência (se houver) — cumprimento','30 dias'),
('Escritura de Permuta',16,'Registro da permuta nas matrículas de todos os imóveis envolvidos','—'),
('Escritura de Permuta',17,'Obtenção das certidões pós-registro','—'),
('Escritura de Permuta',18,'Comunicação ao cliente e entrega das certidões','—'),
('Due Diligence Imobiliária',1,'Definição do escopo da due diligence com o cliente (aquisição, financiamento, incorporação, loteamento)','—'),
('Due Diligence Imobiliária',2,'Análise da cadeia dominial dos últimos 20 anos (matrículas e transcrições)','—'),
('Due Diligence Imobiliária',3,'Verificação de ônus, gravames e restrições reais: hipotecas, penhoras, usufruto, servidões, alienação fiduciária','—'),
('Due Diligence Imobiliária',4,'Análise das certidões de ônus reais e ações reais e reipersecutórias','—'),
('Due Diligence Imobiliária',5,'Análise da situação urbanística: zoneamento, índices construtivos, plano diretor, restrições municipais','—'),
('Due Diligence Imobiliária',6,'Análise ambiental: APP, reserva legal, CAR, licenças ambientais, áreas contaminadas','—'),
('Due Diligence Imobiliária',7,'Certidões pessoais dos proprietários/alienantes: federal, estadual, municipal, protestos, cíveis, criminais, trabalhistas','—'),
('Due Diligence Imobiliária',8,'Análise de contratos e documentos vinculados ao imóvel: promessas, cessões, locações, comodatos','—'),
('Due Diligence Imobiliária',9,'Verificação de débitos fiscais: IPTU/ITR atrasados, taxas condominiais, contribuições de melhoria','—'),
('Due Diligence Imobiliária',10,'Análise de regularidade da construção: habite-se, averbação, CND do INSS','Se houver edificação'),
('Due Diligence Imobiliária',11,'Verificação de confrontantes e situação dos imóveis lindeiros','—'),
('Due Diligence Imobiliária',12,'Análise de georreferenciamento e consistência da descrição tabular (se imóvel rural)','Se rural'),
('Due Diligence Imobiliária',13,'Identificação e classificação dos riscos encontrados (impeditivos, relevantes, aceitáveis)','—'),
('Due Diligence Imobiliária',14,'Elaboração do relatório de due diligence com parecer jurídico','—'),
('Due Diligence Imobiliária',15,'Apresentação ao cliente com recomendações e medidas saneadoras','—'),
('Doação',1,'Análise da matrícula e certidões do imóvel a ser doado','—'),
('Doação',2,'Certidões pessoais do doador: federal, estadual, municipal, protestos, cíveis','—'),
('Doação',3,'Verificar estado civil do doador — outorga conjugal se casado (exceto separação total de bens)','—'),
('Doação',4,'Documentos de representação de pessoa jurídica (se doador for PJ)','Se PJ'),
('Doação',5,'Procuração (se representado por procurador)','Se aplicável'),
('Doação',6,'Definir e redigir as cláusulas restritivas aplicáveis ao caso:','—'),
('Doação',7,'— Incomunicabilidade: impede que o bem se comunique ao cônjuge do donatário (art. 1.668, I, CC)','Se aplicável'),
('Doação',8,'— Impenhorabilidade: impede que credores do donatário penhoram o bem (art. 1.911, CC)','Se aplicável'),
('Doação',9,'— Inalienabilidade: impede a alienação do bem pelo donatário (art. 1.911, CC) — gera automaticamente impenhorabilidade','Se aplicável'),
('Doação',10,'— Reversão: bem retorna ao doador se donatário falecer antes (art. 547, CC)','Se aplicável'),
('Doação',11,'Calcular e recolher o ITCMD (Imposto sobre Transmissão Causa Mortis e Doação) junto à Fazenda Estadual','—'),
('Doação',12,'Documentos cadastrais: espelho cadastral (urbano) ou CCIR + CND/ITR + CAR (rural)','—'),
('Doação',13,'Elaboração da minuta da escritura pública de doação com as cláusulas','—'),
('Doação',14,'Lavratura da escritura pública de doação no Tabelionato de Notas','—'),
('Doação',15,'Assinatura das partes (doador, donatário e cônjuges se necessário)','—'),
('Doação',16,'Protocolo no Registro de Imóveis','Dia 0'),
('Doação',17,'Exame pelo registrador','≤ 30 dias'),
('Doação',18,'Nota de exigência (se houver) — cumprimento','30 dias'),
('Doação',19,'Registro da doação na matrícula','—'),
('Doação',20,'Averbação das cláusulas restritivas na matrícula (incomunicabilidade, impenhorabilidade, inalienabilidade)','Se houver cláusulas'),
('Doação',21,'Obtenção das certidões pós-registro','—'),
('Doação',22,'Comunicação ao cliente e entrega das certidões','—');

-- 4. CONTROLE DE PRAZOS → PROCEDIMENTOS
create or replace function pg_temp.tipo_de(s text) returns text language sql immutable as $$
  select case
    when s ~* 'usucapi' and s ~* 'judicial' and s !~* 'extrajud' then 'Usucapião Judicial'
    when s ~* 'usucapi'                         then 'Usucapião Extrajudicial'
    when s ~* 'retifica'                        then 'Retificação Administrativa'
    when s ~* 'institui[cç][aã]o de condom'     then 'Instituição de Condomínio'
    when s ~* 'incorpora'                       then 'Incorporação de Condomínio'
    when s ~* 'loteamento|desmembramento'       then 'Loteamento e Desmembramento'
    when s ~* '[ae]stremac|[ae]xtremac|[ae]strema[cç][aã]o' then 'Extremação'
    when s ~* 'altera[cç][aã]o de divisas'      then 'Alteração de Divisas'
    when s ~* 'desdobro'                        then 'Desdobro'
    when s ~* 'adjudica'                        then 'Adjudicação Compulsória Extrajudicial'
    when s ~* 'parcelamento.*rural'             then 'Parcelamento de Solo Rural'
    when s ~* 'constru[cç][aã]o' and s ~* 'av'  then 'Averbação de Construção'
    when s ~* 'permuta'                         then 'Escritura de Permuta'
    when s ~* 'compra e venda'                  then 'Escritura de Compra e Venda'
    when s ~* 'doa[cç][aã]o'                    then 'Doação'
    when s ~* 'due diligence'                   then 'Due Diligence Imobiliária'
    else 'Outros'
  end
$$;

-- Victana: a incorporação da planilha é a mesma já cadastrada no sistema
update public.prazos z set processo_id = (select id from public.processos where cliente ilike 'Victana%' order by created_at limit 1)
where z.cliente ilike 'Victana%' and z.processo_id is null and exists (select 1 from public.processos where cliente ilike 'Victana%');

do $$
declare z record; novo public.processos.id%type; t text; st text;
begin
  for z in select * from public.prazos where processo_id is null order by area, cliente loop
    t := pg_temp.tipo_de(coalesce(z.servico, ''));
    st := case
      when z.finalizado then 'Cumprido'
      when z.etapa ~* 'exig|pendencia|dilacao' then 'Aguardando prazo'
      when z.etapa ~* '^iniciar demanda' then 'Não iniciado'
      else 'Em andamento' end;
    insert into public.processos (tipo, cliente, ri_competente, numero_protocolo, responsavel, data_abertura, prazo_final, observacoes, status_geral, created_by)
    values (t, z.cliente, z.orgao, z.numero_protocolo, z.responsavel, z.data_protocolo, z.prazo,
            concat_ws(' — ', z.servico, z.etapa, z.observacoes, z.prazo_obs), st, 'Importação da planilha')
    returning id into novo;
    update public.prazos set processo_id = novo where id = z.id;
    if not z.finalizado then
      insert into public.etapas (processo_id, numero, descricao, prazo_referencia, status)
      select novo, numero, descricao, prazo_referencia, 'Não iniciado' from modelo_etapas where tipo = t;
    end if;
  end loop;
end $$;

-- 5. CLIENTES (um por nome; o que vem entre parênteses no fim do nome é desconsiderado)
create or replace function pg_temp.nome_cliente(s text) returns text language sql immutable as $$
  select trim(regexp_replace(regexp_replace(coalesce(s, ''), '\s*-?\s*\([^)]*\)\s*$', ''), '\s+', ' ', 'g'))
$$;

insert into public.clientes (nome)
select distinct on (lower(n)) n from (
  select pg_temp.nome_cliente(cliente) n from public.processos
  union all
  select pg_temp.nome_cliente(coalesce(p.cliente, z.cliente)) from public.prazos z left join public.processos p on p.id = z.processo_id
) x where n <> ''
on conflict (lower(nome)) do nothing;

update public.processos p set cliente_id = c.id
from public.clientes c where p.cliente_id is null and lower(c.nome) = lower(pg_temp.nome_cliente(p.cliente));

update public.prazos z set cliente_id = p.cliente_id
from public.processos p where z.cliente_id is null and p.id = z.processo_id;

update public.prazos z set cliente_id = c.id
from public.clientes c where z.cliente_id is null and lower(c.nome) = lower(pg_temp.nome_cliente(z.cliente));

-- 6. E-MAILS E ORIENTAÇÕES DO CONTROLE PASSAM A APARECER TAMBÉM NO PROCEDIMENTO
update public.andamentos a set processo_id = z.processo_id
from public.prazos z where a.prazo_id = z.id and a.processo_id is null and z.processo_id is not null;
update public.orientacoes o set processo_id = z.processo_id
from public.prazos z where o.prazo_id = z.id and o.processo_id is null and z.processo_id is not null;

-- Conferência
select 'processos: ' || (select count(*) from public.processos)
  || ' | etapas: ' || (select count(*) from public.etapas)
  || ' | clientes: ' || (select count(*) from public.clientes)
  || ' | prazos sem processo: ' || (select count(*) from public.prazos where processo_id is null)
  || ' | prazos sem cliente: ' || (select count(*) from public.prazos where cliente_id is null) as resultado;
drop table if exists modelo_etapas;
