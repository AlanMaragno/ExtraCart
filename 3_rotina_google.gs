/**
 * CONTROLE EXTRAJUDICIAL — ROTINA AUTOMÁTICA (Google Apps Script)
 * Roda na conta Google do escritório, sem custo.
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

const TABELAS_BACKUP = ['processos', 'etapas', 'andamentos', 'perfis', 'contratos', 'recebimentos', 'despesas', 'prazos', 'orientacoes', 'clientes', 'mensagens', 'lancamentos', 'processos_judiciais', 'tarefas', 'tarefa_comentarios', 'saldo_conta', 'pastas_onedrive', 'atendimentos', 'boletos', 'propostas'];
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
  try { sincronizarAtendimentos_(); } catch (e) { console.log('Atendimentos na agenda: ' + e.message); }
  try { avisarBoletos_(); } catch (e) { console.log('Aviso de boletos: ' + e.message); }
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
    if (p.prazo_final && !p.prazo_concluido_em && !encerrado(p.status_geral)) desejados['ev:p:' + p.id] = {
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

  supa_('get', 'prazos?select=id,cliente,servico,area,orgao,numero_protocolo,prazo&finalizado=eq.false&prazo=not.is.null&prazo_concluido_em=is.null').forEach(z => {
    desejados['ev:z:' + z.id] = {
      data: String(z.prazo).slice(0, 10),
      titulo: 'Prazo: ' + z.cliente + ' — ' + (z.servico || z.area),
      desc: z.area + (z.orgao ? ' · ' + z.orgao : '') + '\nProtocolo: ' + (z.numero_protocolo || '—') + (url ? '\n' + url : ''),
    };
  });

  supa_('get', 'processos_judiciais?select=id,cliente,classe,numero_cnj,vara,prazo,prazo_descricao&situacao=neq.Finalizado&prazo=not.is.null&prazo_concluido_em=is.null').forEach(j => {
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
// 4. AGENDA DE ATENDIMENTOS (consultas marcadas no sistema → Google Agenda)
// ─────────────────────────────────────────────────────────────────
function sincronizarAtendimentos_() {
  const cal = CalendarApp.getDefaultCalendar();
  const convidados = cfg_('AGENDA_CONVIDADOS', false);
  const desde = Utilities.formatDate(new Date(Date.now() - 2 * 86400000), 'America/Sao_Paulo', 'yyyy-MM-dd');
  const lista = supa_('get', 'atendimentos?select=*&data=gte.' + desde);
  lista.forEach(a => {
    const ativo = a.status === 'agendado' || a.status === 'realizado';
    let ev = null;
    if (a.gcal_id) { try { ev = cal.getEventById(a.gcal_id); } catch (e) { ev = null; } }
    if (!ativo) {
      if (ev) { try { ev.deleteEvent(); } catch (e) {} supa_('patch', 'atendimentos?id=eq.' + a.id, { gcal_id: null }, { Prefer: 'return=minimal' }); }
      return;
    }
    const [y, m, d] = String(a.data).split('-').map(Number);
    const [hh, mm] = String(a.hora || '09:00').split(':').map(Number);
    const ini = new Date(y, m - 1, d, hh, mm);
    const fim = new Date(ini.getTime() + (Number(a.duracao_min) || 60) * 60000);
    const titulo = (a.tipo || 'Atendimento') + ': ' + a.cliente + (a.modalidade && a.modalidade !== 'Presencial' ? ' (' + a.modalidade + ')' : '');
    const desc = [a.assunto, a.telefone ? 'Telefone: ' + a.telefone : '', a.responsavel_nome ? 'Responsável: ' + a.responsavel_nome : '', cfg_('SISTEMA_URL', false) || ''].filter(Boolean).join('\n');
    if (ev) {
      if (ev.getTitle() !== titulo) ev.setTitle(titulo);
      if (ev.getStartTime().getTime() !== ini.getTime() || ev.getEndTime().getTime() !== fim.getTime()) ev.setTime(ini, fim);
      ev.setDescription(desc);
      return;
    }
    const opts = { description: desc };
    if (convidados) { opts.guests = convidados; opts.sendInvites = true; }
    ev = cal.createEvent(titulo, ini, fim, opts);
    ev.addPopupReminder(60);
    supa_('patch', 'atendimentos?id=eq.' + a.id, { gcal_id: ev.getId() }, { Prefer: 'return=minimal' });
  });
}

// ─────────────────────────────────────────────────────────────────
// 5. BOLETOS E GUIAS: avisa no dia de emitir
// ─────────────────────────────────────────────────────────────────
function avisarBoletos_() {
  const hoje = Utilities.formatDate(new Date(), 'America/Sao_Paulo', 'yyyy-MM-dd');
  const pend = supa_('get', 'boletos?select=*&status=eq.a_emitir&notificado=eq.false&data_emitir=lte.' + hoje + '&order=data_emitir.asc');
  if (!pend.length) return;
  const emails = supa_('get', 'perfis?select=email_avisos&ativo=eq.true').map(p => p.email_avisos).filter(Boolean);
  if (!emails.length) return;
  const url = cfg_('SISTEMA_URL', false);
  const itens = pend.map(b => '<li style="margin-bottom:8px"><b>' + esc_(b.cliente || '') + '</b> — ' + esc_(b.descricao) +
    (b.valor ? ' · R$ ' + Number(b.valor).toFixed(2).replace('.', ',') : '') + (b.vencimento ? ' · vence ' + b.vencimento.split('-').reverse().join('/') : '') + '</li>').join('');
  MailApp.sendEmail({
    to: emails.join(','),
    subject: '[Controle Extrajudicial] ' + (pend.length === 1 ? 'Emitir boleto: ' + (pend[0].cliente || pend[0].descricao) : pend.length + ' boletos/guias para emitir e enviar'),
    htmlBody: '<div style="font-family:Arial,sans-serif;font-size:14px;color:#1c2b3a"><p>Hoje é dia de emitir e enviar ao cliente:</p><ul>' + itens + '</ul>' +
      (url ? '<p><a href="' + url + '" style="background:#1a3a5c;color:#fff;padding:10px 18px;border-radius:6px;text-decoration:none">Abrir o sistema</a></p>' : '') +
      '<p style="color:#94a3b8;font-size:12px">Aviso automático do Controle Extrajudicial.</p></div>',
    name: 'Controle Extrajudicial',
  });
  supa_('patch', 'boletos?id=in.(' + pend.map(b => b.id).join(',') + ')', { notificado: true }, { Prefer: 'return=minimal' });
}

// ─────────────────────────────────────────────────────────────────
// 6. PROPOSTAS DE HONORÁRIOS NO ONEDRIVE (Microsoft Graph)
//    Configuração única: propriedades MS_CLIENT_ID e MS_CLIENT_SECRET,
//    depois rodar autorizarOneDrive() e abrir o link do registro.
// ─────────────────────────────────────────────────────────────────
const MS_AUTH_ = 'https://login.microsoftonline.com/consumers/oauth2/v2.0';
const MS_ESCOPO_ = 'Files.ReadWrite offline_access User.Read';
const PASTA_PROPOSTAS_ = '3 - Alan Maragno Advocacia Imobiliária/1. Operacional/5. Proposta de Honorários';
const MODELO_PROPOSTA_ = PASTA_PROPOSTAS_ + '/Modelo - Proposta de Honorarios (sistema).docx';
const MESES_PASTA_ = ['Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho', 'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro'];

function msRedirect_() { return 'https://script.google.com/macros/d/' + ScriptApp.getScriptId() + '/usercallback'; }

function autorizarOneDrive() {
  const state = ScriptApp.newStateToken().withMethod('msCallback').withTimeout(3600).createToken();
  const url = MS_AUTH_ + '/authorize?client_id=' + encodeURIComponent(cfg_('MS_CLIENT_ID', true)) +
    '&response_type=code&redirect_uri=' + encodeURIComponent(msRedirect_()) + '&response_mode=query' +
    '&scope=' + encodeURIComponent(MS_ESCOPO_) + '&state=' + encodeURIComponent(state);
  console.log('Abra este link para autorizar o OneDrive:\n' + url);
  return url;
}
function msCallback(request) {
  const code = request.parameter.code;
  if (!code) return HtmlService.createHtmlOutput('Autorização não concluída: ' + (request.parameter.error_description || request.parameter.error || 'sem código'));
  msTrocarToken_({ grant_type: 'authorization_code', code: code });
  return HtmlService.createHtmlOutput('<p style="font-family:Arial">OneDrive autorizado. Pode fechar esta aba.</p>');
}
function msTrocarToken_(extra) {
  const payload = Object.assign({ client_id: cfg_('MS_CLIENT_ID', true), client_secret: cfg_('MS_CLIENT_SECRET', true), redirect_uri: msRedirect_(), scope: MS_ESCOPO_ }, extra);
  const r = UrlFetchApp.fetch(MS_AUTH_ + '/token', { method: 'post', payload: payload, muteHttpExceptions: true });
  const j = JSON.parse(r.getContentText());
  if (!j.access_token) throw new Error('Token Microsoft: ' + (j.error_description || r.getContentText()).slice(0, 300));
  const props = PropertiesService.getScriptProperties();
  if (j.refresh_token) props.setProperty('MS_REFRESH', j.refresh_token);
  props.setProperty('MS_ACCESS', j.access_token);
  props.setProperty('MS_EXPIRA', String(Date.now() + (Number(j.expires_in) - 120) * 1000));
  return j.access_token;
}
function msToken_() {
  const props = PropertiesService.getScriptProperties();
  if (props.getProperty('MS_ACCESS') && Number(props.getProperty('MS_EXPIRA')) > Date.now()) return props.getProperty('MS_ACCESS');
  const rt = props.getProperty('MS_REFRESH');
  if (!rt) throw new Error('OneDrive ainda não autorizado (rode autorizarOneDrive).');
  return msTrocarToken_({ grant_type: 'refresh_token', refresh_token: rt });
}
function graph_(method, caminho, corpo, tipo) {
  const opts = { method: method, headers: { Authorization: 'Bearer ' + msToken_() }, muteHttpExceptions: true };
  if (corpo !== undefined && corpo !== null) {
    if (tipo === 'json') { opts.contentType = 'application/json'; opts.payload = JSON.stringify(corpo); }
    else { opts.contentType = tipo || 'application/octet-stream'; opts.payload = corpo; }
  }
  const r = UrlFetchApp.fetch('https://graph.microsoft.com/v1.0' + caminho, opts);
  if (r.getResponseCode() >= 300) throw new Error('Graph ' + r.getResponseCode() + ': ' + r.getContentText().slice(0, 300));
  return r;
}
const caminhoGraph_ = p => p.split('/').map(encodeURIComponent).join('/');
function testarOneDrive() {
  const r = JSON.parse(graph_('get', '/me/drive/root:/' + caminhoGraph_(MODELO_PROPOSTA_)).getContentText());
  console.log('OneDrive OK. Modelo encontrado: ' + r.name);
}

// Pasta do mês: "5. Proposta de Honorários/2026/12. Dezembro de 2026" (usa a que já existir)
function pastaDoMes_(d) {
  const ano = String(d.getFullYear()), n = d.getMonth() + 1;
  const base = PASTA_PROPOSTAS_ + '/' + ano;
  let filhos = [];
  try { filhos = JSON.parse(graph_('get', '/me/drive/root:/' + caminhoGraph_(base) + ':/children?$select=name,folder&$top=200').getContentText()).value; } catch (e) { filhos = []; }
  const existente = filhos.find(f => f.folder && new RegExp('^' + n + '\\.\\s').test(f.name));
  return base + '/' + (existente ? existente.name : n + '. ' + MESES_PASTA_[n - 1] + ' de ' + ano);
}
// Numeração seguida no ano: olha a pasta do ano e a pasta do mês
function proximoNumero_(pasta) {
  const ano = pasta.split('/').slice(0, -1).join('/');
  let m = 0;
  [ano, pasta].forEach(c => {
    let filhos = [];
    try { filhos = JSON.parse(graph_('get', '/me/drive/root:/' + caminhoGraph_(c) + ':/children?$select=name&$top=500').getContentText()).value; } catch (e) { filhos = []; }
    filhos.forEach(f => { const x = /^(\d+)\s*-\s*Proposta/i.exec(f.name); if (x) m = Math.max(m, Number(x[1])); });
  });
  return m + 1;
}
function nomeArquivo_(s) { return String(s).replace(/[\\/:*?"<>|#%]/g, '-').replace(/\s+/g, ' ').trim().slice(0, 120); }

function gerarPropostas() {
  const PROPS = PropertiesService.getScriptProperties();
  if (!PROPS.getProperty('MS_REFRESH')) return;
  const pend = supa_('get', 'propostas?select=*&status=eq.gerar&order=created_at.asc&limit=5');
  if (!pend.length) return;
  const modelo = graph_('get', '/me/drive/root:/' + caminhoGraph_(MODELO_PROPOSTA_) + ':/content').getBlob();
  pend.forEach(p => {
    try {
      supa_('patch', 'propostas?id=eq.' + p.id, { status: 'gerando', erro: null }, { Prefer: 'return=minimal' });
      const hoje = new Date();
      const partes = Utilities.unzip(modelo.copyBlob().setContentType('application/zip'));
      const novas = partes.map(b => {
        if (b.getName() !== 'word/document.xml') return b;
        const xml = preencherPropostaXml_(b.getDataAsString('UTF-8'), p, hoje);
        return Utilities.newBlob(xml, 'application/xml', 'word/document.xml');
      });
      const pasta = pastaDoMes_(hoje);
      const num = proximoNumero_(pasta);
      const nome = nomeArquivo_(num + ' - Proposta de honorários - ' + p.servico + ' - ' + p.cliente);
      const docx = Utilities.zip(novas, nome + '.docx');
      const up = JSON.parse(graph_('put', '/me/drive/root:/' + caminhoGraph_(pasta + '/' + nome + '.docx') + ':/content', docx.getBytes(),
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document').getContentText());
      let linkPdf = null;
      try {
        const pdf = graph_('get', '/me/drive/items/' + up.id + '/content?format=pdf').getBlob();
        const upPdf = JSON.parse(graph_('put', '/me/drive/root:/' + caminhoGraph_(pasta + '/' + nome + '.pdf') + ':/content', pdf.getBytes(), 'application/pdf').getContentText());
        linkPdf = upPdf.webUrl;
      } catch (e) { console.log('PDF: ' + e.message); }
      supa_('patch', 'propostas?id=eq.' + p.id, { status: 'gerada', numero: num, arquivo_nome: nome, link_docx: up.webUrl, link_pdf: linkPdf, updated_at: new Date().toISOString() }, { Prefer: 'return=minimal' });
    } catch (e) {
      supa_('patch', 'propostas?id=eq.' + p.id, { status: 'erro', erro: String(e.message).slice(0, 500) }, { Prefer: 'return=minimal' });
    }
  });
}
// Roda uma vez para ligar a geração automática (a cada 5 minutos)
function ativarPropostas() {
  ScriptApp.getProjectTriggers().filter(t => t.getHandlerFunction() === 'gerarPropostas').forEach(t => ScriptApp.deleteTrigger(t));
  ScriptApp.newTrigger('gerarPropostas').timeBased().everyMinutes(5).create();
  console.log('Geração automática de propostas ativada.');
}

// ── Preenchimento do modelo de proposta (usado pela rotina do Google)
function extensoReais_(v) {
  const un = ['', 'um', 'dois', 'três', 'quatro', 'cinco', 'seis', 'sete', 'oito', 'nove', 'dez', 'onze', 'doze', 'treze', 'quatorze', 'quinze', 'dezesseis', 'dezessete', 'dezoito', 'dezenove'];
  const dz = ['', '', 'vinte', 'trinta', 'quarenta', 'cinquenta', 'sessenta', 'setenta', 'oitenta', 'noventa'];
  const ct = ['', 'cento', 'duzentos', 'trezentos', 'quatrocentos', 'quinhentos', 'seiscentos', 'setecentos', 'oitocentos', 'novecentos'];
  const ate999 = n => {
    if (n === 0) return '';
    if (n === 100) return 'cem';
    const c = Math.floor(n / 100), r = n % 100, p = [];
    if (c) p.push(ct[c]);
    if (r) p.push(r < 20 ? un[r] : dz[Math.floor(r / 10)] + (r % 10 ? ' e ' + un[r % 10] : ''));
    return p.join(' e ');
  };
  const inteiro = n => {
    if (n === 0) return 'zero';
    const grupos = [], nomes = [['', ''], ['mil', 'mil'], ['milhão', 'milhões'], ['bilhão', 'bilhões']];
    let i = 0;
    while (n > 0) { grupos.push([n % 1000, i]); n = Math.floor(n / 1000); i++; }
    const partes = grupos.filter(g => g[0]).reverse().map(([g, k]) => {
      if (k === 0) return ate999(g);
      if (k === 1) return (g === 1 ? '' : ate999(g) + ' ') + 'mil';
      return ate999(g) + ' ' + nomes[k][g === 1 ? 0 : 1];
    });
    // "e" antes do último grupo quando ele é < 100 ou centena redonda
    if (partes.length > 1) {
      const ult = grupos.find(g => g[0])[0];
      if (ult && (ult < 100 || ult % 100 === 0)) { const u = partes.pop(); return partes.join(' ') + ' e ' + u; }
    }
    return partes.join(' ');
  };
  const cent = Math.round(Number(v) * 100), r = Math.floor(cent / 100), c = cent % 100;
  let txt = '';
  if (r) {
    const milhoes = r >= 1000000 && r % 1000000 === 0;
    txt = inteiro(r) + (milhoes ? ' de reais' : r === 1 ? ' real' : ' reais');
  }
  if (c) txt += (txt ? ' e ' : '') + inteiro(c) + (c === 1 ? ' centavo' : ' centavos');
  return txt || 'zero reais';
}
function moedaBR_(v) {
  return 'R$ ' + Number(v).toFixed(2).replace('.', ',').replace(/\B(?=(\d{3})+(?!\d))/g, '.');
}
function extensoNumero_(n) {
  const t = extensoReais_(n).replace(/ reais$| real$/, '');
  return t;
}
const MESES_EXT_ = ['janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho', 'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro'];
function dataExtenso_(d) { return d.getDate() + ' de ' + MESES_EXT_[d.getMonth()] + ' de ' + d.getFullYear(); }
function escXml_(s) { return String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;'); }

// Recebe o XML do documento e os dados da proposta; devolve o XML preenchido
function preencherPropostaXml_(xml, p, hoje) {
  const letras = 'abcdefghijklmnopqrstuvwxyz';
  const linhas = s => String(s || '').split(/\r?\n/).map(x => x.trim()).filter(Boolean);
  const tratamento = (p.tratamento || 'Prezado(a)') + ' ' + p.cliente;
  const g = p.genero || 'o';
  const art = { o: 'ao', a: 'à', os: 'aos', as: 'às' }[g] || 'ao';
  const art2 = { o: 'do', a: 'da', os: 'dos', as: 'das' }[g] || 'do';
  const imovel = linhas(p.imovel);
  const itens = linhas(p.itens).map((t, i) => letras[i] + ') ' + t.replace(/^[a-z]\)\s*/i, ''));
  // numeração das seções conforme haja ou não identificação do imóvel
  let n = 1; const H = {};
  if (imovel.length) H.H_IMOVEL = (n++) + '. IDENTIFICAÇÃO DO IMÓVEL';
  H.H_OBJETO = (n++) + '. OBJETO DOS SERVIÇOS';
  H.H_HON = (n++) + '. HONORÁRIOS ADVOCATÍCIOS';
  H.H_DESP = (n++) + '. DESPESAS E CUSTOS';
  H.H_VAL = (n++) + '. VALIDADE DA PROPOSTA';
  const ini = Number(p.honorarios_iniciais || 0), exi = Number(p.honorarios_exito || 0);
  const temExito = exi > 0;
  const simples = {
    TRATAMENTO: tratamento, OBJETO: (p.objeto || '').trim(), AREA: p.area || 'imobiliária',
    PAGAMENTO: (p.forma_pagamento || 'a definir entre as partes no momento da formalização contratual.').trim(),
    ART: art, ART2: art2, DATA: dataExtenso_(hoje),
    VALIDADE: (p.validade_dias || 10) + ' (' + extensoNumero_(p.validade_dias || 10) + ')',
    HA_PRE: temExito ? 'a) Honorários iniciais: ' : 'Honorários: ',
    HA_VAL: moedaBR_(ini) + ' (' + extensoReais_(ini) + ')',
    HA_POS: temExito ? ', devidos independentemente do resultado do procedimento;' : '.',
    HB_PRE: 'b) Honorários de êxito: ',
    HB_VAL: temExito ? moedaBR_(exi) + ' (' + extensoReais_(exi) + ')' : '',
    HB_POS: temExito ? ', devidos somente ' + (p.condicao_exito || 'em caso de êxito no procedimento').trim().replace(/\.$/, '') + '.' : '',
  };
  Object.assign(simples, H);
  // paragrafos com marcador que viram várias linhas, ou somem quando vazios
  const multi = { IMOVEL: imovel, ITENS: itens, EXCLUSOES: p.exclusoes && String(p.exclusoes).trim() ? ['Não estão incluídos nesta proposta ' + String(p.exclusoes).trim().replace(/^não estão incluídos nesta proposta\s*/i, '')] : [],
    H_IMOVEL: imovel.length ? [H.H_IMOVEL] : [], HB_VAL: temExito ? null : [] };
  xml = xml.replace(/<w:p[ >][\s\S]*?<\/w:p>/g, par => {
    for (const k in multi) {
      if (par.indexOf('{{' + k + '}}') < 0 || multi[k] === null) continue;
      return multi[k].map(t => par.replace('{{' + k + '}}', escXml_(t))).join('');
    }
    return par;
  });
  xml = xml.replace(/\{\{([A-Z_0-9]+)\}\}/g, (m, k) => (k in simples ? escXml_(simples[k]) : ''));
  return xml.replace(/<w:t>/g, '<w:t xml:space="preserve">');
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
  try { copiaLegivel_(pasta, dados); } catch (e) { console.log('Cópia legível: ' + e.message); }
}

// Cópia legível: um arquivo por tabela (abre no Excel ou no Google Planilhas), refeita todo dia
const NOMES_LEGIVEIS = {
  processos: 'Processos extrajudiciais', etapas: 'Etapas dos processos', andamentos: 'Andamentos e anotações', perfis: 'Usuários',
  contratos: 'Contratos de honorários', recebimentos: 'Recebimentos', despesas: 'Despesas', prazos: 'Prazos', orientacoes: 'Orientações',
  clientes: 'Clientes', mensagens: 'Chat interno', lancamentos: 'Contas a pagar e receber', processos_judiciais: 'Processos judiciais',
  tarefas: 'Tarefas', tarefa_comentarios: 'Comentários das tarefas', saldo_conta: 'Saldo em conta', pastas_onedrive: 'Pastas do OneDrive',
  atendimentos: 'Agenda de atendimentos', boletos: 'Boletos e guias', propostas: 'Propostas de honorários',
};
function csvCampo_(v) {
  if (v === null || v === undefined) return '';
  if (typeof v === 'object') v = JSON.stringify(v);
  v = String(v);
  return /[";\n\r]/.test(v) ? '"' + v.replace(/"/g, '""') + '"' : v;
}
function copiaLegivel_(pastaBackup, dados) {
  const nomePasta = 'Cópia legível (atualizada todo dia)';
  const it = pastaBackup.getFoldersByName(nomePasta);
  const pasta = it.hasNext() ? it.next() : pastaBackup.createFolder(nomePasta);
  const antigos = pasta.getFiles();
  while (antigos.hasNext()) antigos.next().setTrashed(true);
  const quando = Utilities.formatDate(new Date(), 'America/Sao_Paulo', 'dd/MM/yyyy HH:mm');
  TABELAS_BACKUP.forEach(t => {
    const linhas = dados[t] || [];
    const cols = [];
    linhas.forEach(r => Object.keys(r).forEach(k => { if (cols.indexOf(k) < 0) cols.push(k); }));
    const corpo = [cols.map(csvCampo_).join(';')].concat(linhas.map(r => cols.map(c => csvCampo_(r[c])).join(';'))).join('\r\n');
    pasta.createFile((NOMES_LEGIVEIS[t] || t) + '.csv', '\uFEFF' + corpo, MimeType.CSV);
  });
  pasta.createFile('LEIA-ME.txt',
    'Cópia de todos os dados do sistema Controle Extrajudicial, gerada em ' + quando + '.\r\n\r\n' +
    'Cada arquivo .csv é uma tabela do sistema. Abra com o Excel ou com o Google Planilhas.\r\n' +
    'As colunas são separadas por ponto e vírgula. Os campos "id" ligam as tabelas entre si: por exemplo, ' +
    'o processo_id de um andamento é o id do processo em "Processos extrajudiciais".\r\n\r\n' +
    'Na pasta acima ficam os backups completos (backup_AAAA-MM-DD.json) dos últimos ' + DIAS_GUARDAR_BACKUP + ' dias, ' +
    'que servem para restaurar o sistema inteiro.\r\n', MimeType.PLAIN_TEXT);
  console.log('Cópia legível atualizada (' + TABELAS_BACKUP.length + ' tabelas).');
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
