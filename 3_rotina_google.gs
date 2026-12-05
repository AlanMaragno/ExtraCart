/**
 * CONTROLE EXTRAJUDICIAL — ROTINA AUTOMÁTICA (Google Apps Script)
 * Roda na conta alanmaragno.adv@gmail.com, sem custo.
 *
 *  - A cada 15 min: lê os e-mails novos, identifica o processo (protocolo, nº do
 *    processo ou matrícula), registra como andamento e avisa a equipe por e-mail.
 *  - A cada 1 h: lança na Agenda os prazos dos processos e das etapas.
 *  - Todo dia às 3 h: salva uma cópia completa do banco no Google Drive.
 *  - Como acessa o banco várias vezes por dia, o Supabase gratuito não pausa.
 *
 * CONFIGURAÇÃO (Configurações do projeto → Propriedades do script):
 *   SUPA_URL          https://etoenrbfnwofbfmcuddx.supabase.co
 *   SUPA_SECRET_KEY   chave secreta do Supabase (Project Settings → API Keys → Secret key)
 *   AVISAR            e-mails que recebem os avisos, separados por vírgula
 *   SISTEMA_URL       endereço do sistema
 *   AGENDA_CONVIDADOS (opcional) e-mails convidados para os prazos na agenda
 *
 * Depois, execute uma vez a função "instalar" e autorize o acesso.
 */

const TABELAS_BACKUP = ['processos', 'etapas', 'andamentos', 'perfis', 'contratos', 'recebimentos', 'despesas', 'prazos', 'orientacoes', 'clientes', 'mensagens', 'lancamentos', 'processos_judiciais', 'tarefas', 'tarefa_comentarios', 'saldo_conta', 'pastas_onedrive'];
const PALAVRAS_CARTORIO = [
  'registro de imóveis', 'registro de imoveis', 'registro de imóvel', 'cartório', 'cartorio',
  'ofício', 'oficio', 'serventia', 'tabelionato', 'tabelião', 'tabeliao', 'registrador',
  'nota de exigência', 'nota de exigencia', 'nota devolutiva', 'prenotação', 'prenotacao',
  'protocolo', 'matrícula', 'matricula', 'onr', 'registradores', 'sinter', 'e-protocolo',
  'eproc', 'intimação', 'intimacao', 'citação', 'citacao', 'tribunal', 'tjsc', 'tjrs', 'tjpr', 'trf4', 'stj', 'jus.br', 'vara', 'publicação', 'diário de justiça', 'pje',
];
const PASTA_BACKUP = 'Controle Extrajudicial - Backups';
const DIAS_GUARDAR_BACKUP = 60;

// ─────────────────────────────────────────────────────────────────
// CONFIGURAÇÃO E ACESSO AO BANCO
// ─────────────────────────────────────────────────────────────────
function cfg_(nome, obrigatorio) {
  const v = PropertiesService.getScriptProperties().getProperty(nome);
  if (obrigatorio !== false && !v) throw new Error('Falta configurar a propriedade ' + nome);
  return v || '';
}

function supa_(method, caminho, corpo, extraHeaders) {
  const key = cfg_('SUPA_SECRET_KEY');
  const headers = Object.assign({ apikey: key, 'Content-Type': 'application/json', Prefer: 'return=representation' }, extraHeaders || {});
  if (key.indexOf('eyJ') === 0) headers.Authorization = 'Bearer ' + key; // chave antiga (service_role)
  const res = UrlFetchApp.fetch(cfg_('SUPA_URL') + '/rest/v1/' + caminho, {
    method: method, headers: headers, payload: corpo ? JSON.stringify(corpo) : null, muteHttpExceptions: true,
  });
  const cod = res.getResponseCode();
  if (cod >= 300) throw new Error('Supabase ' + cod + ': ' + res.getContentText().slice(0, 300));
  const txt = res.getContentText();
  return txt ? JSON.parse(txt) : [];
}

function buscarTudo_(tabela) {
  const todos = [];
  for (let off = 0; ; off += 1000) {
    const lote = supa_('get', tabela + '?select=*&limit=1000&offset=' + off);
    todos.push.apply(todos, lote);
    if (lote.length < 1000) break;
  }
  return todos;
}

// ─────────────────────────────────────────────────────────────────
// 1. E-MAILS
// ─────────────────────────────────────────────────────────────────
function soDigitos_(s) { return String(s || '').replace(/\D/g, ''); }

function numerosDoProcesso_(p) {
  const lista = [];
  // contexto: palavra que precisa aparecer antes do número (evita confundir com anos e datas)
  // Extrai cada número do campo ("AC015326687; 2º AC015713230" → dois números)
  const add = (valor, peso, contexto) => (String(valor || '').match(/\d[\d.\-]*\d/g) || []).forEach(trecho => {
    const d = soDigitos_(trecho);
    if (d.length < 4) return;
    lista.push({ num: d, peso: peso, contexto: contexto || (d.length < 6 ? 'protoc' : null) });
  });
  add(p.numero_protocolo, 3);
  add(p.numero_processo, 3);
  add(p.matricula, 1, 'matr');
  return lista;
}

function normalizarTexto_(t) {
  // "137.807" → "137807"; "5001234-56.2026.8.24.0064" → só dígitos
  return String(t || '').replace(/(\d)[.\-](?=\d)/g, '$1');
}

function identificarProcesso_(texto, processos) {
  const norm = normalizarTexto_(texto);
  let melhor = null;
  processos.forEach(p => {
    if (p.status_geral === 'Cancelado') return;
    numerosDoProcesso_(p).forEach(n => {
      const antes = n.contexto ? n.contexto + '[^\\d]{0,40}' : '';
      if (new RegExp(antes + '(?<!\\d)' + n.num + '(?!\\d)', 'i').test(norm)) {
        if (!melhor || n.peso > melhor.peso) melhor = { id: p.id, peso: n.peso, p: p };
      }
    });
  });
  return melhor;
}

function pareceCartorio_(remetente, assunto) {
  const t = (remetente + ' ' + assunto).toLowerCase();
  return PALAVRAS_CARTORIO.some(k => t.indexOf(k) >= 0);
}

function verificarEmails() {
  const props = PropertiesService.getScriptProperties();
  const agora = Math.floor(Date.now() / 1000);
  const ultima = Number(props.getProperty('ULTIMA_VERIFICACAO') || (agora - 2 * 86400));
  const desde = ultima - 3600; // 1 h de margem

  const processos = buscarTudo_('processos'); // também mantém o banco ativo
  const prazos = supa_('get', 'prazos?select=id,cliente,servico,area,numero_protocolo,finalizado&finalizado=eq.false')
    .map(z => ({ id: z.id, cliente: z.cliente, tipo: z.servico || z.area, numero_protocolo: z.numero_protocolo, ehPrazo: true }));
  const judiciais = supa_('get', 'processos_judiciais?select=id,cliente,classe,numero_cnj&situacao=neq.Finalizado&numero_cnj=not.is.null')
    .map(j => ({ id: j.id, cliente: j.cliente, tipo: j.classe || 'Processo judicial', numero_processo: j.numero_cnj, ehJudicial: true }));
  const threads = GmailApp.search('after:' + desde + ' -from:me -in:chats -in:spam -in:trash', 0, 100);

  const candidatos = [];
  threads.forEach(th => th.getMessages().forEach(m => {
    if (m.getDate().getTime() / 1000 < desde) return;
    if (m.getFrom().indexOf(Session.getActiveUser().getEmail()) >= 0) return;
    const assunto = m.getSubject() || '(sem assunto)';
    const corpo = m.getPlainBody() || '';
    const txt = assunto + '\n' + corpo;
    const achado = identificarProcesso_(txt, judiciais) || identificarProcesso_(txt, processos) || identificarProcesso_(txt, prazos);
    const temCnj = /\d{7}-?\d{2}\.?\d{4}\.?\d\.?\d{2}\.?\d{4}/.test(txt);
    if (!achado && !temCnj && !pareceCartorio_(m.getFrom(), assunto)) return;
    candidatos.push({ m: m, th: th, assunto: assunto, corpo: corpo, achado: achado });
  }));

  let novos = [];
  if (candidatos.length) {
    const ids = candidatos.map(c => c.m.getId());
    const jaTem = supa_('get', 'andamentos?select=gmail_id&gmail_id=in.(' + ids.map(encodeURIComponent).join(',') + ')')
      .map(r => r.gmail_id);
    novos = candidatos.filter(c => jaTem.indexOf(c.m.getId()) < 0);
  }

  if (novos.length) {
    const linhas = novos.map(c => ({
      processo_id: c.achado && !c.achado.p.ehPrazo && !c.achado.p.ehJudicial ? c.achado.id : null,
      prazo_id: c.achado && c.achado.p.ehPrazo ? c.achado.id : null,
      judicial_id: c.achado && c.achado.p.ehJudicial ? c.achado.id : null,
      origem: 'email',
      data: c.m.getDate().toISOString(),
      titulo: c.assunto.slice(0, 300),
      texto: c.corpo.trim().slice(0, 6000),
      remetente: c.m.getFrom().slice(0, 300),
      gmail_id: c.m.getId(),
      gmail_link: 'https://mail.google.com/mail/u/0/#all/' + c.th.getId(),
      conferido: false,
      autor: 'Rotina automática',
    }));
    supa_('post', 'andamentos?on_conflict=gmail_id', linhas, { Prefer: 'resolution=ignore-duplicates,return=minimal' });
    avisarEquipe_(novos);
  }
  props.setProperty('ULTIMA_VERIFICACAO', String(agora));
  try { avisarTarefas_(); } catch (e) { console.log('Aviso de tarefas: ' + e.message); }
  console.log('E-mails analisados: ' + threads.length + ' conversas; registrados: ' + novos.length);
}

function avisarEquipe_(novos) {
  const destinos = cfg_('AVISAR', false);
  if (!destinos) return;
  const url = cfg_('SISTEMA_URL', false);
  const itens = novos.map(c => {
    const proc = c.achado ? ((c.achado.p.ehJudicial ? 'Judicial: ' : '') + c.achado.p.cliente + ' — ' + c.achado.p.tipo) : 'Processo não identificado (vincular no sistema)';
    return '<li style="margin-bottom:10px"><b>' + esc_(c.assunto) + '</b><br>' +
      '<span style="color:#5a6e82">De: ' + esc_(c.m.getFrom()) + '</span><br>' +
      '<span style="color:#1a3a5c">Processo: ' + esc_(proc) + '</span></li>';
  }).join('');
  const html = '<div style="font-family:Arial,sans-serif;font-size:14px;color:#1c2b3a">' +
    '<p>Chegaram <b>' + novos.length + '</b> e-mail(s) de andamento para conferir:</p><ul>' + itens + '</ul>' +
    (url ? '<p><a href="' + url + '" style="background:#1a3a5c;color:#fff;padding:10px 18px;border-radius:6px;text-decoration:none">Abrir o sistema e conferir</a></p>' : '') +
    '<p style="color:#94a3b8;font-size:12px">Aviso automático do Controle Extrajudicial.</p></div>';
  MailApp.sendEmail({
    to: destinos,
    subject: '[Controle Extrajudicial] ' + novos.length + ' e-mail(s) para conferir',
    htmlBody: html,
    name: 'Controle Extrajudicial',
  });
}

// Avisa por e-mail quem recebeu um card novo no quadro de tarefas
function avisarTarefas_() {
  const pend = supa_('get', 'tarefas?select=id,titulo,descricao,prazo,prioridade,responsavel_id,criado_por_id,criado_por_nome&notificado=eq.false&status=neq.concluido&responsavel_id=not.is.null');
  if (!pend.length) return;
  const pessoas = supa_('get', 'perfis?select=id,nome,email_avisos&ativo=eq.true');
  const url = cfg_('SISTEMA_URL', false);
  const porPessoa = {};
  pend.forEach(t => {
    if (t.responsavel_id === t.criado_por_id) return; // card criado para si mesmo
    (porPessoa[t.responsavel_id] = porPessoa[t.responsavel_id] || []).push(t);
  });
  Object.keys(porPessoa).forEach(pid => {
    const p = pessoas.filter(x => x.id === pid)[0];
    if (!p || !p.email_avisos) return;
    const ts = porPessoa[pid];
    const itens = ts.map(t => '<li style="margin-bottom:10px"><b>' + esc_(t.titulo) + '</b>' +
      (t.prioridade === 'urgente' || t.prioridade === 'alta' ? ' <span style="color:#b91c1c">(' + t.prioridade + ')</span>' : '') + '<br>' +
      '<span style="color:#5a6e82">De: ' + esc_(t.criado_por_nome || '—') + (t.prazo ? ' · prazo ' + t.prazo.split('-').reverse().join('/') : '') + '</span>' +
      (t.descricao ? '<br><span>' + esc_(String(t.descricao).slice(0, 400)) + '</span>' : '') + '</li>').join('');
    MailApp.sendEmail({
      to: p.email_avisos,
      subject: '[Controle Extrajudicial] ' + (ts.length === 1 ? 'Nova tarefa: ' + ts[0].titulo : ts.length + ' tarefas novas para você'),
      htmlBody: '<div style="font-family:Arial,sans-serif;font-size:14px;color:#1c2b3a"><p>Olá, ' + esc_(String(p.nome).split(' ')[0]) + '. Você recebeu:</p><ul>' + itens + '</ul>' +
        (url ? '<p><a href="' + url + '" style="background:#1a3a5c;color:#fff;padding:10px 18px;border-radius:6px;text-decoration:none">Abrir o quadro de tarefas</a></p>' : '') +
        '<p style="color:#94a3b8;font-size:12px">Aviso automático do Controle Extrajudicial.</p></div>',
      name: 'Controle Extrajudicial',
    });
  });
  supa_('patch', 'tarefas?id=in.(' + pend.map(t => t.id).join(',') + ')', { notificado: true }, { Prefer: 'return=minimal' });
}

function esc_(s) {
  return String(s || '').replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
}

// ─────────────────────────────────────────────────────────────────
// 2. AGENDA
// ─────────────────────────────────────────────────────────────────
function dataLocal_(iso) {
  const p = String(iso).slice(0, 10).split('-').map(Number);
  return new Date(p[0], p[1] - 1, p[2]);
}

function sincronizarAgenda() {
  const props = PropertiesService.getScriptProperties();
  const cal = CalendarApp.getDefaultCalendar();
  const convidados = cfg_('AGENDA_CONVIDADOS', false);
  const url = cfg_('SISTEMA_URL', false);
  const encerrado = s => s === 'Cumprido' || s === 'Cancelado';

  const processos = buscarTudo_('processos');
  const porId = {};
  processos.forEach(p => { porId[p.id] = p; });
  const etapas = supa_('get', 'etapas?select=id,processo_id,descricao,prazo_previsto,status&prazo_previsto=not.is.null');

  const desejados = {};
  processos.forEach(p => {
    if (p.prazo_final && !encerrado(p.status_geral)) desejados['ev:p:' + p.id] = {
      data: String(p.prazo_final).slice(0, 10),
      titulo: 'Prazo final: ' + p.cliente + ' — ' + p.tipo,
      desc: 'Protocolo: ' + (p.numero_protocolo || '—') + '\nRI: ' + (p.ri_competente || '—') + (url ? '\n' + url : ''),
    };
  });
  etapas.forEach(e => {
    const p = porId[e.processo_id];
    if (!p || encerrado(e.status) || encerrado(p.status_geral)) return;
    desejados['ev:e:' + e.id] = {
      data: String(e.prazo_previsto).slice(0, 10),
      titulo: 'Etapa: ' + e.descricao.slice(0, 80) + ' — ' + p.cliente,
      desc: 'Processo: ' + p.cliente + ' — ' + p.tipo + (url ? '\n' + url : ''),
    };
  });

  supa_('get', 'prazos?select=id,cliente,servico,area,orgao,numero_protocolo,prazo&finalizado=eq.false&prazo=not.is.null').forEach(z => {
    desejados['ev:z:' + z.id] = {
      data: String(z.prazo).slice(0, 10),
      titulo: 'Prazo: ' + z.cliente + ' — ' + (z.servico || z.area),
      desc: z.area + (z.orgao ? ' · ' + z.orgao : '') + '\nProtocolo: ' + (z.numero_protocolo || '—') + (url ? '\n' + url : ''),
    };
  });

  supa_('get', 'processos_judiciais?select=id,cliente,classe,numero_cnj,vara,prazo,prazo_descricao&situacao=neq.Finalizado&prazo=not.is.null').forEach(j => {
    desejados['ev:j:' + j.id] = {
      data: String(j.prazo).slice(0, 10),
      titulo: 'Prazo judicial: ' + j.cliente + ' — ' + (j.prazo_descricao || j.classe || 'processo'),
      desc: 'Processo: ' + (j.numero_cnj || '—') + (j.vara ? '\n' + j.vara : '') + (url ? '\n' + url : ''),
    };
  });

  const salvos = props.getProperties();
  // Remove eventos de prazos cumpridos, cancelados ou apagados
  Object.keys(salvos).filter(k => k.indexOf('ev:') === 0 && !desejados[k]).forEach(k => {
    try { const ev = cal.getEventById(salvos[k].split('|')[0]); if (ev) ev.deleteEvent(); } catch (err) {}
    props.deleteProperty(k);
  });
  // Cria ou atualiza
  Object.keys(desejados).forEach(k => {
    const d = desejados[k];
    const atual = salvos[k] ? salvos[k].split('|') : null;
    let ev = atual ? cal.getEventById(atual[0]) : null;
    if (ev && atual[1] === d.data && ev.getTitle() === d.titulo) return;
    if (ev) {
      ev.setAllDayDate(dataLocal_(d.data));
      ev.setTitle(d.titulo);
    } else {
      const opts = { description: d.desc };
      if (convidados) { opts.guests = convidados; opts.sendInvites = true; }
      ev = cal.createAllDayEvent(d.titulo, dataLocal_(d.data), opts);
      ev.addPopupReminder(24 * 60);
      ev.addEmailReminder(3 * 24 * 60);
    }
    props.setProperty(k, ev.getId() + '|' + d.data);
  });
  console.log('Agenda: ' + Object.keys(desejados).length + ' prazos sincronizados');
}

// ─────────────────────────────────────────────────────────────────
// 3. BACKUP DIÁRIO NO GOOGLE DRIVE
// ─────────────────────────────────────────────────────────────────
function backupDiario() {
  const dados = { gerado_em: new Date().toISOString() };
  TABELAS_BACKUP.forEach(t => { dados[t] = buscarTudo_(t); });

  const pastas = DriveApp.getFoldersByName(PASTA_BACKUP);
  const pasta = pastas.hasNext() ? pastas.next() : DriveApp.createFolder(PASTA_BACKUP);
  const nome = 'backup_' + Utilities.formatDate(new Date(), 'America/Sao_Paulo', 'yyyy-MM-dd_HHmm') + '.json';
  pasta.createFile(nome, JSON.stringify(dados), MimeType.PLAIN_TEXT);

  const limite = Date.now() - DIAS_GUARDAR_BACKUP * 86400000;
  const arqs = pasta.getFiles();
  while (arqs.hasNext()) {
    const a = arqs.next();
    if (a.getName().indexOf('backup_') === 0 && a.getDateCreated().getTime() < limite) a.setTrashed(true);
  }
  console.log('Backup salvo: ' + nome);
}

// ─────────────────────────────────────────────────────────────────
// INSTALAÇÃO
// ─────────────────────────────────────────────────────────────────
function instalar() {
  ScriptApp.getProjectTriggers().forEach(t => ScriptApp.deleteTrigger(t));
  ScriptApp.newTrigger('verificarEmails').timeBased().everyMinutes(15).create();
  ScriptApp.newTrigger('sincronizarAgenda').timeBased().everyHours(1).create();
  ScriptApp.newTrigger('backupDiario').timeBased().everyDays(1).atHour(3).create();
  testarConexao();
  backupDiario();
  sincronizarAgenda();
  verificarEmails();
  console.log('Instalação concluída.');
}

function testarConexao() {
  const p = supa_('get', 'processos?select=id&limit=1');
  console.log('Conexão com o banco OK (' + p.length + ' registro lido).');
}
