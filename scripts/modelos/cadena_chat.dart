// CadenaTech: chat do Tecnico e do Console Tecnico (2026-11-27). O 2_marca.ps1 copia este arquivo para
// flutter/lib/common/widgets/cadena_chat.dart e liga o ChatModel, a RemotePage, o main.dart e o
// multi_window_manager.dart a ele.
//
// O que muda em relacao ao chat do RustDesk:
//  1. Tres modos (padrao em Configuracoes > Geral, troca por acesso no menu do cabecalho): flutuante por cima da
//     tela remota (move pelo cabecalho, muda de tamanho nas bordas, minimiza num botao com contador e fica
//     transparente com o mouse fora), encaixado na lateral (largura ajustavel na borda) e janela separada. O
//     flutuante e o painel ficam num Stack proprio em volta da tela remota, e nao no OverlayEntry do RustDesk: esse
//     ficava preso ao BlockableOverlayState da RemotePage, que e recriado a cada reconstrucao da pagina, entao na
//     aba do Console o chat sumia ou deixava a tela branca, e a protecao de foco (middleBlocked) voltava a falso
//     (a tela remota tomava o teclado do chat).
//  2. Janela propria do Windows ("Abrir em janela separada"): move para qualquer lugar, inclusive o outro monitor, e
//     muda de tamanho. Todas as janelas do RustDesk ficam no mesmo processo, mas cada uma tem a sua memoria (isolate):
//     a janela do chat pede o envio a janela do acesso (cadena_chat_enviar) e recebe dela cada mensagem
//     (cadena_chat_msg). O modo padrao, a largura do painel e a posicao da janela flutuante e da janela separada
//     ficam nas opcoes locais.
//  3. Historico gravado em disco por computador (<suporte>/cadena_chat/<id>.json, 30 dias, ate 400 mensagens).
//  4. Cada mensagem tem o nome de quem escreveu (operador da conta da API ou o computador do cliente) e a hora,
//     com separadores de dia e de atendimento.
// No Cliente (janela de aprovacao, --cm), desde 2026-12-03, a lateral de chat usa a mesma tela (CadenaChatCliente,
// ligado no server_page.dart): nome de quem escreveu, hora, separadores de dia e de atendimento e historico em disco
// por tecnico. As mensagens do proprio cliente ficam a direita, como "Voce". O painel, o flutuante e a janela
// separada sao so do Tecnico e do Console (cadenaChatAtivo).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dash_chat_2/dash_chat_2.dart' show ChatMessage;
import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/main.dart' show kWindowId, initEnv;
import 'package:flutter_hbb/models/chat_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/user_model.dart';
import 'package:flutter_hbb/theme/style_manager.dart';
import 'package:get/get.dart';
import 'package:flutter_hbb/utils/http_service.dart' as http;
import 'package:path_provider/path_provider.dart';

const int _kMaxMensagens = 400;
const Duration _kRetencao = Duration(days: 30);
const double _kLarguraPadrao = 340;
const double _kLarguraMin = 260;
const double _kLarguraMax = 760;

// Janela flutuante (dentro do acesso, por cima da tela remota)
const double _kFlutLarguraMin = 280;
const double _kFlutAlturaMin = 260;
const double _kPilulaLargura = 290;
const double _kPilulaAltura = 52;

// Opcoes locais (valem para todas as janelas do programa)
const String _kOpModo = 'cadena-chat-modo'; // 'flutuante' (ou vazio), 'painel' ou 'janela'
const String _kOpLargura = 'cadena-chat-largura';
const String _kOpJanela = 'cadena-chat-janela'; // "x,y,largura,altura"
const String _kOpFlutuante = 'cadena-chat-flutuante'; // "x,y,largura,altura" dentro da area do acesso
/// Configuracoes > Geral: a janela flutuante fica transparente com o mouse fora dela (padrao: sim)
const String kCadenaChatTransparente = 'enable-cadena-chat-transparente';

const String kCadenaChatFlutuante = 'flutuante';
const String kCadenaChatPainel = 'painel';
const String kCadenaChatJanela = 'janela';

/// Configuracoes > Geral: onde o chat abre em cada acesso novo
const List<(String, String)> kCadenaChatModos = [
  (kCadenaChatFlutuante, 'Flutuante sobre a tela remota (pode mover e mudar o tamanho)'),
  (kCadenaChatJanela, 'Em janela separada (pode ir para o outro monitor)'),
  (kCadenaChatPainel, 'Encaixado na lateral da tela remota'),
];

String _modoConfig() {
  final v = bind.mainGetLocalOption(key: _kOpModo);
  // no console web nao ha janela separada
  return (v == kCadenaChatJanela && !isWeb) || v == kCadenaChatPainel
      ? v
      : kCadenaChatFlutuante;
}

/// Valor mostrado nas Configuracoes
final RxString cadenaChatModoConfig = RxString(_modoConfig());

Future<void> cadenaDefinirModoChat(String modo) async {
  cadenaChatModoConfig.value = modo;
  await bind.mainSetLocalOption(key: _kOpModo, value: modo);
}

// Chamadas entre a janela do acesso (dona) e a janela do chat
const String _kAbrir = 'cadena_chat_abrir'; // dona -> chat: abre (ou reaproveita) a janela
const String _kMsg = 'cadena_chat_msg'; // dona -> chat: mensagem nova
const String _kEncerrado = 'cadena_chat_encerrado'; // dona -> chat: acesso encerrado ou movido
const String _kEnviar = 'cadena_chat_enviar'; // chat -> dona: enviar texto ao cliente
const String _kFechou = 'cadena_chat_fechou'; // chat -> dona: janela fechada (acoplar = voltar ao painel)

/// Verdadeiro no Tecnico e no Console (so acessam), no desktop, fora da janela de aprovacao, e no console web
bool cadenaChatAtivo(ChatModel m) =>
    (isWeb || (isDesktop && bind.isOutgoingOnly())) && !m.isConnManager;

// ---------------------------------------------------------------- arquivos (desktop) ou armazenamento do navegador
//
// No desktop o historico e a fila de envio ficam em <suporte>/cadena_chat. No console web nao ha disco: ficam nas
// opcoes locais do cliente web (localStorage do navegador), com a chave cadena-chat:<nome>

Future<String?> _lerGuardado(String nome) async {
  if (isWeb) {
    final v = bind.mainGetLocalOption(key: 'cadena-chat:$nome');
    return v.isEmpty ? null : v;
  }
  final base = await getApplicationSupportDirectory();
  final f = File('${base.path}${Platform.pathSeparator}cadena_chat'
      '${Platform.pathSeparator}${nome.replaceAll('/', Platform.pathSeparator)}');
  return await f.exists() ? await f.readAsString() : null;
}

/// conteudo nulo apaga
Future<void> _gravarGuardado(String nome, String? conteudo) async {
  if (isWeb) {
    await bind.mainSetLocalOption(
        key: 'cadena-chat:$nome', value: conteudo ?? '');
    return;
  }
  final base = await getApplicationSupportDirectory();
  final f = File('${base.path}${Platform.pathSeparator}cadena_chat'
      '${Platform.pathSeparator}${nome.replaceAll('/', Platform.pathSeparator)}');
  if (conteudo == null) {
    if (await f.exists()) await f.delete();
    return;
  }
  await f.parent.create(recursive: true);
  final tmp = File('${f.path}.tmp');
  await tmp.writeAsString(conteudo, flush: true);
  await tmp.rename(f.path);
}

/// Verdadeiro no Cliente (so recebe acesso), na janela de aprovacao do desktop
bool cadenaChatClienteAtivo(ChatModel m) =>
    isDesktop && m.isConnManager && !bind.isOutgoingOnly();

String _sessao(ChatModel m) => m.parent.target?.sessionId.toString() ?? '';

// ---------------------------------------------------------------- painel, flutuante e janela (lado do acesso)

final _aberto = Expando<RxBool>('cadena-chat-aberto');
final _focar = Expando<bool>('cadena-chat-focar');
final _modoAtual = Expando<RxString>('cadena-chat-modo');
final _escolhido = Expando<String>('cadena-chat-escolhido'); // trocado pelo tecnico neste acesso
final _minimizado = Expando<RxBool>('cadena-chat-minimizado');
final _naoLidas = Expando<RxInt>('cadena-chat-nao-lidas');

/// Chat aberto dentro da janela do acesso (painel ou flutuante) nesta sessao
RxBool cadenaPainelAberto(ChatModel m) => _aberto[m] ??= false.obs;
RxString _modo(ChatModel m) => _modoAtual[m] ??= RxString(_modoConfig());
RxBool _min(ChatModel m) => _minimizado[m] ??= false.obs;
RxInt _lidas(ChatModel m) => _naoLidas[m] ??= 0.obs;

/// Abre o chat. focar = o tecnico pediu (botao da barra); quando abre sozinho por uma mensagem do cliente, o
/// teclado continua na tela remota (e a janela flutuante minimizada continua minimizada)
void cadenaAbrirPainel(ChatModel m, {required bool focar}) {
  if (_janelaDe.containsKey(_sessao(m))) {
    if (focar) _mostrarJanela(_janelaDe[_sessao(m)]!);
    return;
  }
  final aberto = cadenaPainelAberto(m);
  if (!aberto.value) _modo(m).value = _escolhido[m] ?? _modoConfig();
  if (_modo(m).value == kCadenaChatJanela) {
    cadenaDestacarChat(m, focar: focar);
    return;
  }
  if (focar) {
    _min(m).value = false;
    _lidas(m).value = 0;
  }
  if (aberto.value) {
    if (focar) m.requestChatInputFocus();
    return;
  }
  _focar[m] = focar;
  aberto.value = true;
}

void cadenaFecharPainel(ChatModel m) {
  cadenaPainelAberto(m).value = false;
  _min(m).value = false;
  if (m.inputNode.hasFocus) m.inputNode.unfocus();
}

/// Botao "Chat" da barra do acesso
void cadenaAlternarPainel(ChatModel m) {
  if (!_janelaDe.containsKey(_sessao(m)) &&
      cadenaPainelAberto(m).value &&
      !_min(m).value) {
    cadenaFecharPainel(m);
  } else {
    cadenaAbrirPainel(m, focar: true);
  }
}

/// Menu "Onde mostrar o chat" (so vale para este acesso; o padrao fica nas Configuracoes)
void cadenaMudarModoChat(ChatModel m, String modo) {
  _escolhido[m] = modo;
  if (modo == kCadenaChatJanela) {
    cadenaDestacarChat(m);
    return;
  }
  _modo(m).value = modo;
  _min(m).value = false;
  _lidas(m).value = 0;
  if (!cadenaPainelAberto(m).value) {
    _focar[m] = true;
    cadenaPainelAberto(m).value = true;
  } else {
    m.requestChatInputFocus();
  }
}

void _minimizar(ChatModel m, bool minimizar) {
  _min(m).value = minimizar;
  if (minimizar) {
    if (m.inputNode.hasFocus) m.inputNode.unfocus();
  } else {
    _lidas(m).value = 0;
    m.requestChatInputFocus();
  }
}

final Map<String, int> _janelaDe = {}; // sessao -> janela do chat aberta
final List<int> _livres = []; // janelas de chat escondidas, para reaproveitar
final Map<String, ChatModel> _modelos = {}; // sessao -> modelo, para as chamadas da janela do chat

Future<void> _mostrarJanela(int janela) async {
  final c = WindowController.fromWindowId(janela);
  await c.show();
  await c.focus();
}

Rect _quadroSalvo() {
  final p = bind
      .mainGetLocalOption(key: _kOpJanela)
      .split(',')
      .map(double.tryParse)
      .toList();
  if (p.length == 4 && p.every((v) => v != null) && p[2]! >= 300 && p[3]! >= 300) {
    return Rect.fromLTWH(p[0]!, p[1]!, p[2]!, p[3]!);
  }
  return const Rect.fromLTWH(120, 120, 420, 640);
}

/// Leva o chat desta sessao para uma janela propria do Windows
Future<void> cadenaDestacarChat(ChatModel m, {bool focar = true}) async {
  final ffi = m.parent.target;
  if (ffi == null) return;
  final s = ffi.sessionId.toString();
  _modelos[s] = m;
  cadenaFecharPainel(m);
  _modo(m).value = kCadenaChatJanela;
  _lidas(m).value = 0;
  final ja = _janelaDe[s];
  if (ja != null) {
    if (focar) await _mostrarJanela(ja);
    return;
  }
  await cadenaConversa(m).gravarAgora();
  final args = jsonEncode({
    'cadena_chat': true,
    'dono': kWindowId ?? kMainWindowId,
    'sessao': s,
    'id': ffi.id,
    'nome': cadenaNomeCliente(ffi),
    'usuario': ffi.ffiModel.pi.username,
    'focar': focar,
  });
  int janela;
  if (_livres.isNotEmpty) {
    janela = _livres.removeLast();
    _janelaDe[s] = janela;
    await DesktopMultiWindow.invokeMethod(janela, _kAbrir, args);
  } else {
    final c = await DesktopMultiWindow.createWindow(args);
    janela = c.windowId;
    _janelaDe[s] = janela;
    if (isWindows) c.setInitBackgroundColor(cadenaPaleta.lateral);
    await c.setFrame(_quadroSalvo());
    await c.setTitle('Chat · ${cadenaNomeCliente(ffi)}');
  }
}

/// Chamadas da janela do chat para a janela do acesso (multi_window_manager.dart)
Future<dynamic> Function(MethodCall, int)? cadenaChatEmbrulhar(
    Future<dynamic> Function(MethodCall, int)? tratar) {
  return (call, deJanela) async {
    if (call.method == _kEnviar || call.method == _kFechou) {
      return _tratarDaJanela(call, deJanela);
    }
    return tratar?.call(call, deJanela);
  };
}

Future<dynamic> _tratarDaJanela(MethodCall call, int deJanela) async {
  final a = jsonDecode('${call.arguments}');
  if (a is! Map) return null;
  final s = '${a['sessao']}';
  final m = _modelos[s];
  if (call.method == _kEnviar) {
    final texto = '${a['texto'] ?? ''}';
    if (m == null || texto.trim().isEmpty) return false;
    m.send(ChatMessage(text: texto, user: m.me, createdAt: DateTime.now()));
    return true;
  }
  // _kFechou
  if (_janelaDe[s] == deJanela) _janelaDe.remove(s);
  if (!_livres.contains(deJanela)) _livres.add(deJanela);
  if (a['acoplar'] == true && m != null) {
    // Volta para dentro do acesso: o modo das Configuracoes, ou flutuante se o padrao for a janela separada
    final padrao = _modoConfig();
    cadenaMudarModoChat(
        m, padrao == kCadenaChatJanela ? kCadenaChatFlutuante : padrao);
  }
  return true;
}

/// FFI.close: avisa a janela do chat (acesso encerrado ou movido para outra janela)
void cadenaChatSessaoFechada(ChatModel m, bool encerrou) {
  if (!cadenaChatAtivo(m)) return;
  final s = _sessao(m);
  final janela = _janelaDe.remove(s);
  _modelos.remove(s);
  if (janela == null) return;
  if (!_livres.contains(janela)) _livres.add(janela);
  DesktopMultiWindow.invokeMethod(
          janela, _kEncerrado, jsonEncode({'sessao': s, 'movido': !encerrou}))
      .catchError((_) {});
}

// ---------------------------------------------------------------- nomes

/// Nome do operador (conta da API) que esta atendendo
String cadenaNomeTecnico() {
  final info = UserModel.getLocalUserInfo();
  final nome = '${info?['display_name'] ?? ''}'.trim();
  if (nome.isNotEmpty) return nome;
  final usuario = '${info?['name'] ?? ''}'.trim();
  return usuario.isNotEmpty ? usuario : 'Técnico';
}

/// Nome do cliente: o apelido do painel, o nome do computador ou o usuario do Windows
String cadenaNomeCliente(FFI ffi) {
  final apelido = bind.mainGetPeerOptionSync(id: ffi.id, key: 'alias').trim();
  if (apelido.isNotEmpty) return apelido;
  final pi = ffi.ffiModel.pi;
  if (pi.hostname.trim().isNotEmpty) return pi.hostname.trim();
  if (pi.username.trim().isNotEmpty) return pi.username.trim();
  return 'Cliente';
}

String _iniciais(String nome) {
  final partes =
      nome.trim().split(RegExp(r'[\s._-]+')).where((p) => p.isNotEmpty);
  if (partes.isEmpty) return '?';
  return partes.take(2).map((p) => p.characters.first.toUpperCase()).join();
}

String _hora(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String _dia(DateTime d) {
  final hoje = DateTime.now();
  final so = DateTime(d.year, d.month, d.day);
  final diff = DateTime(hoje.year, hoje.month, hoje.day).difference(so).inDays;
  if (diff == 0) return 'Hoje';
  if (diff == 1) return 'Ontem';
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

// ---------------------------------------------------------------- historico

class CadenaMensagem {
  final String texto;
  final bool doTecnico;
  final String nome;
  final DateTime quando;
  final String sessao;

  CadenaMensagem(
      {required this.texto,
      required this.doTecnico,
      required this.nome,
      required this.quando,
      required this.sessao});

  Map<String, dynamic> toJson() => {
        't': texto,
        'tec': doTecnico,
        'n': nome,
        'q': quando.millisecondsSinceEpoch,
        's': sessao,
      };

  static CadenaMensagem? fromJson(dynamic j) {
    if (j is! Map) return null;
    final t = j['t'], q = j['q'];
    if (t is! String || q is! int) return null;
    return CadenaMensagem(
      texto: t,
      doTecnico: j['tec'] == true,
      nome: '${j['n'] ?? ''}',
      quando: DateTime.fromMillisecondsSinceEpoch(q),
      sessao: '${j['s'] ?? ''}',
    );
  }

  bool mesma(CadenaMensagem o) =>
      o.texto == texto &&
      o.doTecnico == doTecnico &&
      o.quando.millisecondsSinceEpoch == quando.millisecondsSinceEpoch;
}

/// Conversa com um computador: mensagens em memoria e no arquivo
class CadenaConversa {
  final String peerId;
  final mensagens = <CadenaMensagem>[].obs;
  ChatModel? _dono;
  Future<void>? _carga;
  Timer? _gravacao;

  CadenaConversa(this.peerId);

  static String _nome(String id) =>
      '${id.replaceAll(RegExp(r'[^0-9A-Za-z_-]'), '_')}.json';

  /// Le o arquivo e junta com o que ja chegou nesta janela (sem repetir)
  Future<void> carregar({bool forcar = false}) {
    if (_carga != null && !forcar) return _carga!;
    return _carga = () async {
      try {
        final txt = await _lerGuardado(_nome(peerId));
        if (txt == null) return;
        final lista = jsonDecode(txt);
        if (lista is! List) return;
        final lidas = lista
            .map(CadenaMensagem.fromJson)
            .whereType<CadenaMensagem>()
            .toList();
        final novas = mensagens.where((m) => !lidas.any(m.mesma)).toList();
        mensagens.assignAll([...lidas, ...novas]
          ..sort((a, b) => a.quando.compareTo(b.quando)));
      } catch (e) {
        debugPrint('CadenaTech: historico do chat de $peerId: $e');
      }
    }();
  }

  /// gravar = falso na janela do chat: quem grava e a janela do acesso
  void adicionar(CadenaMensagem m, {bool gravar = true}) {
    if (mensagens.any(m.mesma)) return;
    mensagens.add(m);
    if (!gravar) return;
    _gravacao?.cancel();
    _gravacao = Timer(const Duration(milliseconds: 400), _gravar);
  }

  Future<void> gravarAgora() async {
    if (_gravacao?.isActive == true) {
      _gravacao!.cancel();
      await _gravar();
    }
  }

  Future<void> _gravar() async {
    try {
      await carregar();
      final limite = DateTime.now().subtract(_kRetencao);
      var lista = mensagens.where((m) => m.quando.isAfter(limite)).toList();
      if (lista.length > _kMaxMensagens) {
        lista = lista.sublist(lista.length - _kMaxMensagens);
      }
      await _gravarGuardado(
          _nome(peerId), jsonEncode(lista.map((m) => m.toJson()).toList()));
    } catch (e) {
      debugPrint('CadenaTech: gravar o chat de $peerId: $e');
    }
  }
}

final Map<String, CadenaConversa> _conversas = {};

/// Conversa da sessao. Outra sessao (acesso movido entre o Console e a janela separada, ou reconexao) rele o
/// arquivo, porque a memoria de cada janela e separada
CadenaConversa cadenaConversa(ChatModel m) {
  final id = m.parent.target?.id ?? '';
  final c = _conversas.putIfAbsent(id, () => CadenaConversa(id));
  if (!identical(c._dono, m)) {
    c._dono = m;
    c.carregar(forcar: true);
  }
  return c;
}

/// Chamado pelo ChatModel.insertMessage: grava cada mensagem enviada ou recebida e repassa a janela do chat. key e a
/// conversa (tecnico + conexao) na janela de aprovacao do Cliente
void cadenaChatRegistrar(ChatModel m, ChatMessage msg, [MessageKey? key]) {
  if (key != null && cadenaChatClienteAtivo(m)) {
    _registrarNoCliente(m, msg, key);
    return;
  }
  if (!cadenaChatAtivo(m)) return;
  final ffi = m.parent.target;
  if (ffi == null || msg.text.trim().isEmpty) return;
  final doTecnico = msg.user.id == m.me.id;
  final s = ffi.sessionId.toString();
  final nova = CadenaMensagem(
    texto: msg.text,
    doTecnico: doTecnico,
    nome: doTecnico ? cadenaNomeTecnico() : cadenaNomeCliente(ffi),
    quando: msg.createdAt,
    sessao: s,
  );
  cadenaConversa(m).adicionar(nova);
  _paraApi(ffi, nova);
  if (!doTecnico && (!cadenaPainelAberto(m).value || _min(m).value)) {
    _lidas(m).value++;
  }
  final janela = _janelaDe[s];
  if (janela != null) {
    DesktopMultiWindow.invokeMethod(janela, _kMsg, jsonEncode(nova.toJson()))
        .catchError((_) {});
  }
}

// ---------------------------------------------------------------- envio para a API (banco de dados)
//
// Cada mensagem do atendimento (do tecnico e do cliente) vai para /api/cadena/chat com o token da conta logada, e o
// painel mostra a conversa no B.I. O que nao foi enviado (sem internet, API fora, sem login) fica numa fila em disco,
// <suporte>/cadena_chat/_envio/<sessao>.json, e e reenviado a cada minuto e quando o programa abre de novo. A API
// ignora a mensagem que ja tem (mesmo uid), entao reenviar nao duplica.

const int _kEnvioLote = 100;
final Map<String, Map<String, dynamic>> _fila = {}; // uid -> mensagem
bool _filaLida = false;
bool _enviando = false;
Timer? _novaTentativa;

String _uid(CadenaMensagem m) =>
    '${m.sessao}-${m.quando.millisecondsSinceEpoch}-${m.doTecnico ? 't' : 'c'}-${m.texto.length}';

Future<Directory> _pastaEnvio() async {
  final base = await getApplicationSupportDirectory();
  return Directory('${base.path}${Platform.pathSeparator}cadena_chat'
      '${Platform.pathSeparator}_envio');
}

String _arquivoSessao(String sessao) =>
    '${sessao.replaceAll(RegExp(r'[^0-9A-Za-z_-]'), '_')}.json';

void _paraApi(FFI ffi, CadenaMensagem m) {
  final uid = _uid(m);
  _fila[uid] = {
    'uid': uid,
    'cliente': ffi.id,
    'cliente_nome': cadenaNomeCliente(ffi),
    'sessao': m.sessao,
    'tec': m.doTecnico,
    'nome': cadenaNomeTecnico(),
    'texto': m.texto,
    'q': m.quando.millisecondsSinceEpoch,
  };
  () async {
    await _lerFila();
    await _gravarFila({m.sessao});
    await _enviarFila();
  }();
}

/// Abre a fila deixada por execucoes anteriores (uma vez por janela) e tenta enviar
void cadenaChatIniciarEnvio() {
  if (_filaLida) return;
  () async {
    await _lerFila();
    await _enviarFila();
  }();
}

Future<void> _lerFila() async {
  if (_filaLida) return;
  _filaLida = true;
  try {
    // console web: a fila inteira numa opcao local
    if (isWeb) {
      final txt = await _lerGuardado('_envio.json');
      final lista = txt == null ? null : jsonDecode(txt);
      if (lista is List) {
        for (final j in lista) {
          if (j is Map && j['uid'] is String) {
            _fila.putIfAbsent(j['uid'], () => Map<String, dynamic>.from(j));
          }
        }
      }
      return;
    }
    final pasta = await _pastaEnvio();
    if (!await pasta.exists()) return;
    await for (final f in pasta.list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      try {
        final lista = jsonDecode(await f.readAsString());
        if (lista is! List) continue;
        for (final j in lista) {
          if (j is Map && j['uid'] is String) {
            _fila.putIfAbsent(j['uid'], () => Map<String, dynamic>.from(j));
          }
        }
      } catch (_) {}
    }
  } catch (e) {
    debugPrint('CadenaTech: fila do chat: $e');
  }
}

/// Grava em disco o que ainda falta enviar das sessoes indicadas (apaga o arquivo da sessao que ficou vazia)
Future<void> _gravarFila(Set<String> sessoes) async {
  try {
    if (isWeb) {
      await _gravarGuardado('_envio.json',
          _fila.isEmpty ? null : jsonEncode(_fila.values.toList()));
      return;
    }
    final pasta = await _pastaEnvio();
    for (final s in sessoes) {
      final itens = _fila.values.where((j) => j['sessao'] == s).toList();
      final f = File('${pasta.path}${Platform.pathSeparator}${_arquivoSessao(s)}');
      if (itens.isEmpty) {
        if (await f.exists()) await f.delete();
        continue;
      }
      await pasta.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(itens), flush: true);
      await tmp.rename(f.path);
    }
  } catch (e) {
    debugPrint('CadenaTech: gravar a fila do chat: $e');
  }
}

Future<void> _enviarFila() async {
  if (_enviando || _fila.isEmpty) return;
  _enviando = true;
  _novaTentativa?.cancel();
  try {
    while (_fila.isNotEmpty) {
      // sem conta logada nao ha para quem enviar: espera o login
      if (bind.mainGetLocalOption(key: 'access_token').isEmpty) break;
      final lote = _fila.values.take(_kEnvioLote).toList();
      final url = await bind.mainGetApiServer();
      if (url.isEmpty) break;
      // O http_service do RustDesk (que respeita o proxy) guarda a resposta pelo endereco: o "j" deixa cada pedido
      // com endereco proprio, porque varias janelas do programa podem enviar ao mesmo tempo. Sem timeout aqui: o
      // lado em Rust ja tem o dele e precisa terminar
      final r = await http.post(
          Uri.parse('$url/api/cadena/chat'
              '?j=${kWindowId ?? 0}-${DateTime.now().microsecondsSinceEpoch}'),
          headers: {...getHttpHeaders(), 'Content-Type': 'application/json'},
          body: jsonEncode({'mensagens': lote}));
      if (r.statusCode != 200) {
        debugPrint('CadenaTech: envio do chat: HTTP ${r.statusCode}');
        break;
      }
      final sessoes = <String>{};
      for (final j in lote) {
        _fila.remove(j['uid']);
        sessoes.add('${j['sessao']}');
      }
      await _gravarFila(sessoes);
    }
  } catch (e) {
    debugPrint('CadenaTech: envio do chat: $e');
  } finally {
    _enviando = false;
    if (_fila.isNotEmpty) {
      _novaTentativa = Timer(const Duration(minutes: 1), _enviarFila);
    }
  }
}

// ---------------------------------------------------------------- Cliente (janela de aprovacao)

// connId recomeca a cada vez que o programa abre: junto com a hora em que o programa abriu, marca o atendimento
final int _inicioDoPrograma = DateTime.now().millisecondsSinceEpoch;
String _sessaoCm(MessageKey k) => '${k.connId}-$_inicioDoPrograma';

final Map<String, CadenaConversa> _conversasCm = {};

/// Conversa do cliente com um tecnico (pelo ID do tecnico), com o historico do disco
CadenaConversa _conversaCm(String peerId) =>
    _conversasCm.putIfAbsent(peerId, () => CadenaConversa(peerId)..carregar());

/// Nome do tecnico: o que o programa dele manda (operador da conta da API ou o nome definido nele)
String _nomeDoTecnico(MessageKey k) {
  for (final c in gFFI.serverModel.clients) {
    if (c.id == k.connId && c.name.trim().isNotEmpty) return c.name.trim();
  }
  return 'Técnico';
}

void _registrarNoCliente(ChatModel m, ChatMessage msg, MessageKey key) {
  if (msg.text.trim().isEmpty || key.peerId.isEmpty) return;
  final doCliente = msg.user.id == m.me.id;
  _conversaCm(key.peerId).adicionar(CadenaMensagem(
    texto: msg.text,
    doTecnico: !doCliente,
    nome: doCliente ? 'Você' : _nomeDoTecnico(key),
    quando: msg.createdAt,
    sessao: _sessaoCm(key),
  ));
}

class _FonteCliente implements _Fonte {
  final ChatModel m;
  final MessageKey k;
  _FonteCliente(this.m, this.k);
  @override
  bool get ladoCliente => true;
  @override
  RxList<CadenaMensagem> get mensagens => _conversaCm(k.peerId).mensagens;
  @override
  String get nomeCliente => _nomeDoTecnico(k);
  @override
  String get idCliente => k.peerId;
  @override
  String get usuario => '';
  @override
  String get sessao => _sessaoCm(k);
  @override
  FocusNode get foco => m.inputNode;
  @override
  TextEditingController get texto => m.textController;
  @override
  final RxBool encerrado = false.obs;
  @override
  void enviar() {
    final t = m.textController.text;
    if (t.trim().isEmpty) return;
    m.send(ChatMessage(text: t, user: m.me, createdAt: DateTime.now()));
    m.textController.clear();
  }
}

/// Lateral de chat da janela de aprovacao do Cliente (no lugar do ChatPage do RustDesk)
class CadenaChatCliente extends StatelessWidget {
  final ChatModel chatModel;
  const CadenaChatCliente({Key? key, required this.chatModel})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    cadenaCarregarEstilo();
    final k = chatModel.currentKey;
    if (k.peerId.isEmpty) return const SizedBox.shrink();
    return _CadenaChatVista(
      key: ValueKey('cm-${k.peerId}-${k.connId}'),
      fonte: _FonteCliente(chatModel, k),
      acoes: const [],
      borda: false,
    );
  }
}

// ---------------------------------------------------------------- fonte de dados da tela

/// O que a tela do chat precisa, venha da janela do acesso (painel), da janela propria ou da janela do Cliente
abstract class _Fonte {
  /// Na janela do Cliente: as mensagens do tecnico ficam a esquerda e as do cliente a direita
  bool get ladoCliente;
  RxList<CadenaMensagem> get mensagens;
  String get nomeCliente;
  String get idCliente;
  String get usuario;
  String get sessao;
  FocusNode get foco;
  TextEditingController get texto;
  RxBool get encerrado;
  void enviar();
}

class _FontePainel implements _Fonte {
  final FFI ffi;
  _FontePainel(this.ffi);
  ChatModel get _m => ffi.chatModel;
  @override
  bool get ladoCliente => false;
  @override
  RxList<CadenaMensagem> get mensagens => cadenaConversa(_m).mensagens;
  @override
  String get nomeCliente => cadenaNomeCliente(ffi);
  @override
  String get idCliente => ffi.id;
  @override
  String get usuario => ffi.ffiModel.pi.username;
  @override
  String get sessao => ffi.sessionId.toString();
  @override
  FocusNode get foco => _m.inputNode;
  @override
  TextEditingController get texto => _m.textController;
  @override
  final RxBool encerrado = false.obs;
  @override
  void enviar() {
    final t = _m.textController.text;
    if (t.trim().isEmpty) return;
    _m.send(ChatMessage(text: t, user: _m.me, createdAt: DateTime.now()));
    _m.textController.clear();
  }
}

// ---------------------------------------------------------------- painel (dentro da janela do acesso)

final RxDouble _largura = RxDouble(-1);

double get _larguraPainel {
  if (_largura.value < 0) {
    final v = double.tryParse(bind.mainGetLocalOption(key: _kOpLargura));
    _largura.value =
        (v ?? _kLarguraPadrao).clamp(_kLarguraMin, _kLarguraMax).toDouble();
  }
  return _largura.value;
}

/// RemotePage: tela remota com o chat encaixado a direita (painel) ou flutuando por cima dela. A arvore fica
/// sempre igual (Stack > Row > Expanded > remoto) para a tela remota nao ser recriada ao trocar de modo
Widget cadenaComChat(FFI ffi, Widget remoto) {
  final m = ffi.chatModel;
  if (!cadenaChatAtivo(m)) return remoto;
  cadenaCarregarEstilo();
  cadenaChatIniciarEnvio(); // reenvia a API o que ficou de execucoes anteriores
  return Stack(
    children: [
      Positioned.fill(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: remoto),
            Obx(() => cadenaPainelAberto(m).value &&
                    _modo(m).value == kCadenaChatPainel
                ? CadenaChatPainel(ffi: ffi)
                : const SizedBox.shrink()),
          ],
        ),
      ),
      // So o quadro do chat recebe o mouse; fora dele os cliques vao para a tela remota
      Positioned.fill(
        child: LayoutBuilder(
          builder: (context, c) => Obx(() => cadenaPainelAberto(m).value &&
                  _modo(m).value == kCadenaChatFlutuante
              ? _CadenaChatFlutuante(
                  ffi: ffi, area: Size(c.maxWidth, c.maxHeight))
              : const SizedBox.shrink()),
        ),
      ),
    ],
  );
}

/// Botao do cabecalho com o menu "Onde mostrar o chat"
_Acao _acaoModo(ChatModel m, String atual) => _Acao(
      icone: Icons.picture_in_picture_alt_outlined,
      dica: 'Onde mostrar o chat',
      aoClicar: () {},
      menu: [
        for (final o in [
          (kCadenaChatFlutuante, Icons.picture_in_picture_alt_outlined,
              'Flutuante sobre a tela remota'),
          (kCadenaChatPainel, Icons.vertical_split_outlined,
              'Encaixado na lateral'),
          // no console web nao ha janela separada
          if (!isWeb)
            (kCadenaChatJanela, Icons.open_in_new_rounded,
                'Janela separada (outro monitor)'),
        ])
          (o.$2, o.$3, o.$1 == atual, () => cadenaMudarModoChat(m, o.$1)),
      ],
    );

class CadenaChatPainel extends StatefulWidget {
  final FFI ffi;
  const CadenaChatPainel({Key? key, required this.ffi}) : super(key: key);

  @override
  State<CadenaChatPainel> createState() => _CadenaChatPainelState();
}

class _CadenaChatPainelState extends State<CadenaChatPainel> {
  late final _FontePainel _fonte = _FontePainel(widget.ffi);

  @override
  void initState() {
    super.initState();
    if (_focar[widget.ffi.chatModel] == true) {
      WidgetsBinding.instance.addPostFrameCallback(
          (_) => widget.ffi.chatModel.requestChatInputFocus());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final p = cadenaPaleta;
      final largura = _larguraPainel;
      return SizedBox(
        width: largura,
        child: Stack(
          children: [
            Positioned.fill(
              child: _CadenaChatVista(
                fonte: _fonte,
                borda: true,
                acoes: [
                  _acaoModo(widget.ffi.chatModel, kCadenaChatPainel),
                  _Acao(
                      icone: Icons.close_rounded,
                      dica: 'Fechar o chat (a conversa fica guardada)',
                      aoClicar: () => cadenaFecharPainel(widget.ffi.chatModel)),
                ],
              ),
            ),
            // Borda esquerda: arrastar muda a largura do painel
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 6,
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeLeftRight,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragUpdate: (d) {
                    _largura.value = (_largura.value - d.delta.dx)
                        .clamp(_kLarguraMin, _kLarguraMax)
                        .toDouble();
                  },
                  onHorizontalDragEnd: (_) => bind.mainSetLocalOption(
                      key: _kOpLargura,
                      value: _largura.value.round().toString()),
                  child: Container(color: p.borda.withOpacity(0)),
                ),
              ),
            ),
          ],
        ),
      );
    });
  }
}

// ---------------------------------------------------------------- janela flutuante (dentro da janela do acesso)

/// Posicao e tamanho da janela flutuante, relativos a area do acesso. So muda ao arrastar (nunca no build)
final Rx<Rect?> _quadroFlut = Rx<Rect?>(null);
Rect? _flutSalvo;
bool _flutLido = false;

double _entre(double v, double a, double b) =>
    b < a ? a : (v < a ? a : (v > b ? b : v));

Rect _ajustarFlut(Rect r, Size area) {
  final w =
      _entre(r.width, math.min(_kFlutLarguraMin, area.width), area.width);
  final h =
      _entre(r.height, math.min(_kFlutAlturaMin, area.height), area.height);
  return Rect.fromLTWH(_entre(r.left, 0, area.width - w),
      _entre(r.top, 0, area.height - h), w, h);
}

Rect _lerQuadroFlut(Size area) {
  if (!_flutLido) {
    _flutLido = true;
    final p = bind
        .mainGetLocalOption(key: _kOpFlutuante)
        .split(',')
        .map(double.tryParse)
        .toList();
    if (p.length == 4 && p.every((v) => v != null)) {
      _flutSalvo = Rect.fromLTWH(p[0]!, p[1]!, p[2]!, p[3]!);
    }
  }
  // Padrao: no canto direito, abaixo da barra do acesso
  final r = _quadroFlut.value ??
      _flutSalvo ??
      Rect.fromLTWH(area.width - 376, 56, 360, math.min(560, area.height - 72));
  return _ajustarFlut(r, area);
}

void _gravarQuadroFlut() {
  final r = _quadroFlut.value;
  if (r == null) return;
  _flutSalvo = r;
  bind.mainSetLocalOption(
      key: _kOpFlutuante,
      value:
          '${r.left.round()},${r.top.round()},${r.width.round()},${r.height.round()}');
}

class _CadenaChatFlutuante extends StatefulWidget {
  final FFI ffi;
  final Size area;
  const _CadenaChatFlutuante({required this.ffi, required this.area});

  @override
  State<_CadenaChatFlutuante> createState() => _CadenaChatFlutuanteState();
}

class _CadenaChatFlutuanteState extends State<_CadenaChatFlutuante> {
  late final _FontePainel _fonte = _FontePainel(widget.ffi);
  bool _sobre = false; // mouse em cima do chat
  ChatModel get _m => widget.ffi.chatModel;

  @override
  void initState() {
    super.initState();
    _m.inputNode.addListener(_aoMudarFoco);
    if (_focar[_m] == true && !_min(_m).value) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _m.requestChatInputFocus());
    }
  }

  @override
  void dispose() {
    _m.inputNode.removeListener(_aoMudarFoco);
    super.dispose();
  }

  void _aoMudarFoco() {
    if (mounted) setState(() {});
  }

  void _mover(Offset d) {
    final area = widget.area;
    _quadroFlut.value = _ajustarFlut(_lerQuadroFlut(area).shift(d), area);
  }

  void _redimensionar(Offset d,
      {bool esq = false, bool dir = false, bool cima = false, bool baixo = false}) {
    final area = widget.area;
    final r = _lerQuadroFlut(area);
    final minL = math.min(_kFlutLarguraMin, area.width);
    final minA = math.min(_kFlutAlturaMin, area.height);
    var l = r.left, t = r.top, ri = r.right, b = r.bottom;
    if (esq) l = _entre(l + d.dx, 0, ri - minL);
    if (dir) ri = _entre(ri + d.dx, l + minL, area.width);
    if (cima) t = _entre(t + d.dy, 0, b - minA);
    if (baixo) b = _entre(b + d.dy, t + minA, area.height);
    _quadroFlut.value = Rect.fromLTRB(l, t, ri, b);
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final p = cadenaPaleta;
      final area = widget.area;
      final r = _lerQuadroFlut(area);
      final minimizado = _min(_m).value;
      final lidas = _lidas(_m).value;
      Rect q;
      Widget corpo;
      if (minimizado) {
        final w = math.min(_kPilulaLargura, area.width);
        final h = math.min(_kPilulaAltura, area.height);
        // Fica no canto do quadro mais perto da borda da tela
        final esq = r.center.dx > area.width / 2 ? r.right - w : r.left;
        q = Rect.fromLTWH(_entre(esq, 0, area.width - w),
            _entre(r.top, 0, area.height - h), w, h);
        corpo = _pilula(p, lidas);
      } else {
        q = r;
        corpo = _quadro(p);
      }
      final transparente = !minimizado &&
          !_sobre &&
          !_m.inputNode.hasFocus &&
          mainGetLocalBoolOptionSync(kCadenaChatTransparente);
      return Stack(
        children: [
          Positioned.fromRect(
            rect: q,
            child: MouseRegion(
              cursor: SystemMouseCursors.basic,
              onEnter: (_) => setState(() => _sobre = true),
              onExit: (_) => setState(() => _sobre = false),
              child: AnimatedOpacity(
                opacity: transparente ? 0.6 : 1,
                duration: const Duration(milliseconds: 180),
                child: corpo,
              ),
            ),
          ),
        ],
      );
    });
  }

  Widget _quadro(CadenaPaleta p) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.borda),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.35),
              blurRadius: 18,
              offset: const Offset(0, 6)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: Stack(
          children: [
            Positioned.fill(
              child: _CadenaChatVista(
                fonte: _fonte,
                borda: false,
                arrastar: (d) => _mover(d.delta),
                fimArrasto: (_) => _gravarQuadroFlut(),
                acoes: [
                  _Acao(
                      icone: Icons.remove_rounded,
                      dica:
                          'Minimizar (as mensagens novas do cliente aparecem no contador)',
                      aoClicar: () => _minimizar(_m, true)),
                  _acaoModo(_m, kCadenaChatFlutuante),
                  _Acao(
                      icone: Icons.close_rounded,
                      dica: 'Fechar o chat (a conversa fica guardada)',
                      aoClicar: () => cadenaFecharPainel(_m)),
                ],
              ),
            ),
            ..._alcas(),
          ],
        ),
      ),
    );
  }

  // Bordas e cantos: arrastar muda o tamanho
  List<Widget> _alcas() {
    const g = 6.0, k = 14.0;
    Widget alca(
            {double? left,
            double? top,
            double? right,
            double? bottom,
            double? width,
            double? height,
            required MouseCursor cursor,
            bool esq = false,
            bool dir = false,
            bool cima = false,
            bool baixo = false}) =>
        Positioned(
          left: left,
          top: top,
          right: right,
          bottom: bottom,
          width: width,
          height: height,
          child: MouseRegion(
            cursor: cursor,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanUpdate: (d) => _redimensionar(d.delta,
                  esq: esq, dir: dir, cima: cima, baixo: baixo),
              onPanEnd: (_) => _gravarQuadroFlut(),
              child: const SizedBox.expand(),
            ),
          ),
        );
    const lr = SystemMouseCursors.resizeLeftRight;
    const ud = SystemMouseCursors.resizeUpDown;
    const d1 = SystemMouseCursors.resizeUpLeftDownRight;
    const d2 = SystemMouseCursors.resizeUpRightDownLeft;
    return [
      alca(left: 0, top: k, bottom: k, width: g, cursor: lr, esq: true),
      alca(right: 0, top: k, bottom: k, width: g, cursor: lr, dir: true),
      alca(top: 0, left: k, right: k, height: g, cursor: ud, cima: true),
      alca(bottom: 0, left: k, right: k, height: g, cursor: ud, baixo: true),
      alca(left: 0, top: 0, width: k, height: k, cursor: d1, esq: true, cima: true),
      alca(right: 0, top: 0, width: k, height: k, cursor: d2, dir: true, cima: true),
      alca(left: 0, bottom: 0, width: k, height: k, cursor: d2, esq: true, baixo: true),
      alca(right: 0, bottom: 0, width: k, height: k, cursor: d1, dir: true, baixo: true),
    ];
  }

  // Minimizado: nome do cliente, contador e a ultima mensagem que chegou
  Widget _pilula(CadenaPaleta p, int lidas) {
    final nome = _fonte.nomeCliente;
    String? ultima;
    if (lidas > 0) {
      for (final x in _fonte.mensagens.reversed) {
        if (!x.doTecnico) {
          ultima = x.texto.replaceAll(RegExp(r'\s+'), ' ');
          break;
        }
      }
    }
    final alerta = lidas > 0;
    return Theme(
      data: cadenaTema(p),
      child: Material(
        type: MaterialType.transparency,
        child: MouseRegion(
          cursor: SystemMouseCursors.move,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _minimizar(_m, false),
            onPanUpdate: (d) => _mover(d.delta),
            onPanEnd: (_) => _gravarQuadroFlut(),
            child: Container(
              padding: const EdgeInsets.only(left: 9, right: 2),
              decoration: BoxDecoration(
                color: p.lateral,
                borderRadius: BorderRadius.circular(26),
                border: Border.all(
                    color: alerta ? p.destaque : p.borda,
                    width: alerta ? 1.6 : 1),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withOpacity(0.35),
                      blurRadius: 14,
                      offset: const Offset(0, 4)),
                ],
              ),
              child: Row(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      _avatar(nome, p.destaque, 34),
                      if (alerta)
                        Positioned(
                          right: -5,
                          top: -5,
                          child: Container(
                            constraints:
                                const BoxConstraints(minWidth: 18, minHeight: 18),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: const Color(0xFFE5484D),
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(color: p.lateral, width: 1.5),
                            ),
                            child: Text(lidas > 99 ? '99+' : '$lidas',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700)),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(nome,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: p.texto,
                                fontSize: 13,
                                fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(ultima ?? 'Chat minimizado · clique para abrir',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: alerta ? p.texto : p.textoSuave,
                                fontSize: 11.5)),
                      ],
                    ),
                  ),
                  _botaoAcao(
                      _Acao(
                          icone: Icons.open_in_full_rounded,
                          dica: 'Abrir o chat',
                          aoClicar: () => _minimizar(_m, false)),
                      p),
                  _botaoAcao(
                      _Acao(
                          icone: Icons.close_rounded,
                          dica: 'Fechar o chat (a conversa fica guardada)',
                          aoClicar: () => cadenaFecharPainel(_m)),
                      p),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- janela propria do chat

/// main.dart: janela criada pelo cadenaDestacarChat (argumento cadena_chat)
Future<void> cadenaRodarJanelaChat(int janela, Map<String, dynamic> args) async {
  await initEnv(kAppTypeDesktopRemote);
  cadenaCarregarEstilo();
  final c = WindowController.fromWindowId(janela);
  await c.showTitleBar(true);
  await c.setPreventClose(true);
  final estado = _JanelaChat(janela);
  DesktopMultiWindow.setMethodHandler(estado.tratar);
  DesktopMultiWindow.addListener(estado);
  estado.abrir(args);
  runApp(Obx(() => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Chat',
        theme: cadenaTema(cadenaPaleta),
        home: _TelaJanelaChat(estado),
      )));
  await estado.mostrar();
}

class _JanelaChat with MultiWindowListener implements _Fonte {
  final int janela;
  _JanelaChat(this.janela) {
    foco = FocusNode(onKeyEvent: (_, e) {
      if (e is! KeyDownEvent) return KeyEventResult.ignored;
      final enter = e.logicalKey == LogicalKeyboardKey.enter ||
          e.logicalKey == LogicalKeyboardKey.numpadEnter;
      if (enter && !HardwareKeyboard.instance.isShiftPressed) {
        enviar();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    });
  }

  int dono = kMainWindowId;
  bool _focar = true;
  final _dados = <String, String>{}.obs;
  CadenaConversa _conversa = CadenaConversa('');
  final RxInt _versao = 0.obs; // troca de conversa (janela reaproveitada)

  @override
  bool get ladoCliente => false;
  @override
  late final FocusNode foco;
  @override
  final TextEditingController texto = TextEditingController();
  @override
  final RxBool encerrado = false.obs;
  @override
  RxList<CadenaMensagem> get mensagens => _conversa.mensagens;
  @override
  String get nomeCliente => _dados['nome'] ?? 'Cliente';
  @override
  String get idCliente => _dados['id'] ?? '';
  @override
  String get usuario => _dados['usuario'] ?? '';
  @override
  String get sessao => _dados['sessao'] ?? '';

  void abrir(Map<String, dynamic> a) {
    dono = (a['dono'] as int?) ?? kMainWindowId;
    _focar = a['focar'] != false;
    _dados.assignAll({
      'sessao': '${a['sessao'] ?? ''}',
      'id': '${a['id'] ?? ''}',
      'nome': '${a['nome'] ?? 'Cliente'}',
      'usuario': '${a['usuario'] ?? ''}',
    });
    encerrado.value = false;
    texto.clear();
    _conversa = CadenaConversa(idCliente);
    _conversa.carregar();
    _versao.value++;
    WindowController.fromWindowId(janela).setTitle('Chat · $nomeCliente');
  }

  Future<void> mostrar() async {
    final c = WindowController.fromWindowId(janela);
    await c.show();
    if (_focar) {
      await c.focus();
    } else {
      // Aberto por uma mensagem do cliente: o teclado volta para a janela do acesso
      try {
        await WindowController.fromWindowId(dono).focus();
      } catch (_) {}
    }
  }

  Future<dynamic> tratar(MethodCall call, int deJanela) async {
    switch (call.method) {
      case _kAbrir:
        final a = jsonDecode('${call.arguments}');
        if (a is Map<String, dynamic>) {
          abrir(a);
          await mostrar();
        }
        return true;
      case _kMsg:
        final m = CadenaMensagem.fromJson(jsonDecode('${call.arguments}'));
        if (m != null) _conversa.adicionar(m, gravar: false);
        return true;
      case _kEncerrado:
        final a = jsonDecode('${call.arguments}');
        if (a is Map && a['movido'] == true) {
          await _fechar(avisar: false);
        } else {
          encerrado.value = true;
        }
        return true;
    }
    return null;
  }

  @override
  void enviar() {
    final t = texto.text;
    if (t.trim().isEmpty || encerrado.value) return;
    DesktopMultiWindow.invokeMethod(
            dono, _kEnviar, jsonEncode({'sessao': sessao, 'texto': t}))
        .then((ok) {
      if (ok == true) {
        texto.clear();
      } else {
        encerrado.value = true;
      }
    }).catchError((_) {
      encerrado.value = true;
    });
  }

  /// Volta o chat para o painel ao lado da tela remota
  Future<void> acoplar() => _fechar(acoplar: true);

  Future<void> _fechar({bool acoplar = false, bool avisar = true}) async {
    final c = WindowController.fromWindowId(janela);
    try {
      final q = await c.getFrame();
      if (q.width >= 300 && q.height >= 300) {
        await bind.mainSetLocalOption(
            key: _kOpJanela,
            value:
                '${q.left.round()},${q.top.round()},${q.width.round()},${q.height.round()}');
      }
    } catch (_) {}
    var vivo = true;
    if (avisar) {
      try {
        await DesktopMultiWindow.invokeMethod(
            dono, _kFechou, jsonEncode({'sessao': sessao, 'acoplar': acoplar}));
      } catch (_) {
        vivo = false; // a janela do acesso ja fechou
      }
    }
    if (vivo) {
      await c.hide(); // fica escondida para ser reaproveitada pela janela do acesso
    } else {
      await c.setPreventClose(false);
      await c.close();
    }
  }

  @override
  void onWindowClose() {
    _fechar();
  }
}

class _TelaJanelaChat extends StatelessWidget {
  final _JanelaChat estado;
  const _TelaJanelaChat(this.estado);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: cadenaPaleta.lateral,
      body: Obx(() {
        estado._versao.value; // nova conversa ao reaproveitar a janela
        return _CadenaChatVista(
          key: ValueKey(estado._versao.value),
          fonte: estado,
          borda: false,
          focarAoAbrir: estado._focar,
          acoes: [
            _Acao(
                icone: Icons.move_down_rounded,
                dica: 'Voltar para dentro da janela do acesso',
                aoClicar: estado.acoplar),
          ],
        );
      }),
    );
  }
}

// ---------------------------------------------------------------- tela do chat (painel e janela)

class _Acao {
  final IconData icone;
  final String dica;
  final VoidCallback aoClicar;
  /// Menu no lugar do clique: (icone, texto, marcado, ao escolher)
  final List<(IconData, String, bool, VoidCallback)>? menu;
  const _Acao(
      {required this.icone,
      required this.dica,
      required this.aoClicar,
      this.menu});
}

Widget _avatar(String nome, Color cor, double tamanho) => Container(
      width: tamanho,
      height: tamanho,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: cor.withOpacity(0.18),
        shape: BoxShape.circle,
        border: Border.all(color: cor.withOpacity(0.55)),
      ),
      child: Text(_iniciais(nome),
          style: TextStyle(
              color: cor,
              fontSize: tamanho * 0.36,
              fontWeight: FontWeight.w700)),
    );

Widget _botaoAcao(_Acao a, CadenaPaleta p) {
  final icone = Icon(a.icone, size: 19, color: p.textoSuave);
  final menu = a.menu;
  if (menu == null) {
    return IconButton(
      tooltip: a.dica,
      splashRadius: 18,
      icon: icone,
      onPressed: a.aoClicar,
    );
  }
  return PopupMenuButton<int>(
    tooltip: a.dica,
    icon: icone,
    splashRadius: 18,
    color: p.superficie,
    position: PopupMenuPosition.under,
    onSelected: (i) => menu[i].$4(),
    itemBuilder: (_) => [
      for (var i = 0; i < menu.length; i++)
        PopupMenuItem<int>(
          value: i,
          height: 38,
          child: Row(children: [
            Icon(menu[i].$1,
                size: 18, color: menu[i].$3 ? p.destaque : p.textoSuave),
            const SizedBox(width: 10),
            Expanded(
                child: Text(menu[i].$2,
                    style: TextStyle(
                        color: p.texto,
                        fontSize: 13,
                        fontWeight:
                            menu[i].$3 ? FontWeight.w600 : FontWeight.w400))),
            if (menu[i].$3)
              Icon(Icons.check_rounded, size: 17, color: p.destaque),
          ]),
        ),
    ],
  );
}

class _CadenaChatVista extends StatefulWidget {
  final _Fonte fonte;
  final List<_Acao> acoes;
  final bool borda;
  final bool focarAoAbrir;
  /// Janela flutuante: arrastar o cabecalho move o quadro
  final GestureDragUpdateCallback? arrastar;
  final GestureDragEndCallback? fimArrasto;
  const _CadenaChatVista(
      {Key? key,
      required this.fonte,
      required this.acoes,
      required this.borda,
      this.focarAoAbrir = false,
      this.arrastar,
      this.fimArrasto})
      : super(key: key);

  @override
  State<_CadenaChatVista> createState() => _CadenaChatVistaState();
}

class _CadenaChatVistaState extends State<_CadenaChatVista> {
  final _rolagem = ScrollController();
  Worker? _aoMudar;

  _Fonte get _f => widget.fonte;

  @override
  void initState() {
    super.initState();
    _aoMudar = ever(_f.mensagens, (_) => _paraOFim());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _paraOFim(animar: false);
      if (widget.focarAoAbrir) _f.foco.requestFocus();
    });
  }

  @override
  void dispose() {
    _aoMudar?.dispose();
    _rolagem.dispose();
    super.dispose();
  }

  // A lista e invertida (reverse: true): o fim da conversa e a posicao 0
  void _paraOFim({bool animar = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_rolagem.hasClients) return;
      if (animar) {
        _rolagem.animateTo(0,
            duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      } else {
        _rolagem.jumpTo(0);
      }
    });
  }

  // O Obx fica dentro do LayoutBuilder: o GetX so acompanha o que e lido durante o construtor do proprio Obx, e o
  // construtor do LayoutBuilder roda depois (no layout). Com o Obx por fora, a lista lida ali nao era acompanhada e
  // as mensagens que chegavam depois (historico carregado, mensagem do cliente) nao apareciam
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) => Obx(() {
        final p = cadenaPaleta;
        final lista = _lista(p, c.maxWidth);
        final encerrado = _f.encerrado.value;
        return Theme(
          data: cadenaTema(p),
          child: Container(
            decoration: BoxDecoration(
              color: p.lateral,
              border: widget.borda
                  ? Border(left: BorderSide(color: p.borda))
                  : null,
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                children: [
                  _cabecalho(p),
                  Divider(height: 1, color: p.borda),
                  Expanded(child: lista),
                  if (encerrado) _avisoEncerrado(p),
                  Divider(height: 1, color: p.borda),
                  _escrever(p),
                ],
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _cabecalho(CadenaPaleta p) {
    final nome = _f.nomeCliente;
    final usuario = _f.usuario.trim();
    final cabecalho = Container(
      height: 64,
      padding: const EdgeInsets.only(left: 14, right: 6),
      child: Row(
        children: [
          _avatar(nome, p.destaque, 38),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(nome,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: p.texto,
                        fontSize: 14,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 3),
                Row(children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                        color: _f.encerrado.value
                            ? p.textoSuave
                            : const Color(0xFF32BEA6),
                        shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      '${_f.ladoCliente ? 'Suporte técnico · ' : ''}'
                      'ID ${formatID(_f.idCliente)}'
                      '${usuario.isNotEmpty && usuario != nome ? ' · $usuario' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: p.textoSuave, fontSize: 11.5),
                    ),
                  ),
                ]),
              ],
            ),
          ),
          for (final a in widget.acoes) _botaoAcao(a, p),
        ],
      ),
    );
    if (widget.arrastar == null) return cabecalho;
    return MouseRegion(
      cursor: SystemMouseCursors.move,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: widget.arrastar,
        onPanEnd: widget.fimArrasto,
        child: cabecalho,
      ),
    );
  }

  Widget _avisoEncerrado(CadenaPaleta p) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        color: p.superficie,
        child: Text(
          'Acesso encerrado. A conversa fica guardada e volta quando você acessar este computador de novo.',
          style: TextStyle(color: p.textoSuave, fontSize: 11.5, height: 1.35),
        ),
      );

  Widget _lista(CadenaPaleta p, double largura) {
    final msgs = _f.mensagens.toList();
    if (msgs.isEmpty) return _vazio(p);
    final sessao = _f.sessao;
    final itens = <Widget>[];
    CadenaMensagem? ant;
    var marcouEste = false;
    for (final m in msgs) {
      final novoDia = ant == null ||
          ant.quando.year != m.quando.year ||
          ant.quando.month != m.quando.month ||
          ant.quando.day != m.quando.day;
      if (ant == null && m.sessao != sessao) {
        itens.add(_marco('Atendimentos anteriores', p));
      }
      if (!marcouEste && m.sessao == sessao && ant != null) {
        itens.add(_marco('Este atendimento', p));
      }
      if (m.sessao == sessao) marcouEste = true;
      if (novoDia) itens.add(_separadorDia(_dia(m.quando), p));
      final agrupa = !novoDia &&
          ant.doTecnico == m.doTecnico &&
          ant.sessao == m.sessao &&
          m.quando.difference(ant.quando).inMinutes < 3;
      itens.add(_mensagem(m, agrupa, m.sessao != sessao, p, largura));
      ant = m;
    }
    final invertidos = itens.reversed.toList();
    return SelectionArea(
      child: ListView.builder(
        controller: _rolagem,
        reverse: true,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        itemCount: invertidos.length,
        itemBuilder: (_, i) => invertidos[i],
      ),
    );
  }

  Widget _vazio(CadenaPaleta p) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.forum_outlined, size: 40, color: p.textoSuave),
              const SizedBox(height: 12),
              Text('Nenhuma mensagem ainda',
                  style: TextStyle(
                      color: p.texto,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(
                _f.ladoCliente
                    ? 'Escreva aqui para falar com o técnico que está atendendo você. '
                        'A conversa fica guardada neste computador.'
                    : 'O que você escrever aqui aparece para o cliente na janela do suporte. '
                        'A conversa fica guardada neste computador.',
                textAlign: TextAlign.center,
                style:
                    TextStyle(color: p.textoSuave, fontSize: 12, height: 1.4),
              ),
            ],
          ),
        ),
      );

  Widget _separadorDia(String texto, CadenaPaleta p) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: p.superficie,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: p.borda),
            ),
            child: Text(texto,
                style: TextStyle(
                    color: p.textoSuave,
                    fontSize: 11,
                    fontWeight: FontWeight.w600)),
          ),
        ),
      );

  Widget _marco(String texto, CadenaPaleta p) => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 2),
        child: Row(children: [
          Expanded(child: Divider(color: p.borda)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(texto.toUpperCase(),
                style: TextStyle(
                    color: p.textoSuave,
                    fontSize: 10,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w700)),
          ),
          Expanded(child: Divider(color: p.borda)),
        ]),
      );

  Widget _mensagem(CadenaMensagem m, bool agrupa, bool anterior,
      CadenaPaleta p, double largura) {
    // Tecnico: as mensagens dele a direita. Cliente: as do cliente a direita e as do tecnico a esquerda
    final meu = _f.ladoCliente ? !m.doTecnico : m.doTecnico;
    final corBolha = meu ? p.destaque : p.superficie;
    final corTexto = meu ? Colors.white : p.texto;
    const r = Radius.circular(12);
    const canto = Radius.circular(3);
    final bolha = Container(
      constraints: BoxConstraints(maxWidth: largura * 0.78),
      padding: const EdgeInsets.fromLTRB(11, 8, 11, 7),
      decoration: BoxDecoration(
        color: corBolha,
        border: meu ? null : Border.all(color: p.borda),
        borderRadius: BorderRadius.only(
          topLeft: (!meu && !agrupa) ? canto : r,
          topRight: (meu && !agrupa) ? canto : r,
          bottomLeft: r,
          bottomRight: r,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            widthFactor: 1,
            child: Text(m.texto,
                style:
                    TextStyle(color: corTexto, fontSize: 13.5, height: 1.35)),
          ),
          const SizedBox(height: 3),
          Text(_hora(m.quando),
              style: TextStyle(
                  color: meu ? Colors.white70 : p.textoSuave, fontSize: 10)),
        ],
      ),
    );
    final cabeca = agrupa
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 4, left: 2, right: 2),
            child: Text(
              meu
                  ? (_f.ladoCliente ? 'Você' : '${m.nome} (você)')
                  : m.nome,
              style: TextStyle(
                  color: meu ? p.textoSuave : p.destaque,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600),
            ),
          );
    return Opacity(
      opacity: anterior ? 0.6 : 1,
      child: Padding(
        padding: EdgeInsets.only(top: agrupa ? 3 : 10),
        child: Column(
          crossAxisAlignment:
              meu ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [cabeca, bolha],
        ),
      ),
    );
  }

  Widget _escrever(CadenaPaleta p) {
    final bloqueado = _f.encerrado.value;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  focusNode: _f.foco,
                  controller: _f.texto,
                  enabled: !bloqueado,
                  minLines: 1,
                  maxLines: 5,
                  keyboardType: TextInputType.multiline,
                  style: TextStyle(color: p.texto, fontSize: 13.5),
                  cursorColor: p.destaque,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: bloqueado
                        ? 'Acesso encerrado'
                        : _f.ladoCliente
                            ? 'Escreva uma mensagem para o técnico…'
                            : 'Escreva uma mensagem para o cliente…',
                    hintStyle: TextStyle(color: p.textoSuave, fontSize: 13),
                    filled: true,
                    fillColor: p.superficie,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 11),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: p.borda),
                    ),
                    disabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: p.borda),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: p.destaque, width: 1.4),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _f.texto,
                builder: (_, v, __) {
                  final pode = !bloqueado && v.text.trim().isNotEmpty;
                  return Tooltip(
                    message: 'Enviar (Enter)',
                    child: Material(
                      color: pode ? p.destaque : p.superficie,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: pode ? _f.enviar : null,
                        child: SizedBox(
                          width: 40,
                          height: 40,
                          child: Icon(Icons.send_rounded,
                              size: 19,
                              color: pode ? Colors.white : p.textoSuave),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: Text('Enter envia · Shift+Enter quebra a linha',
                style: TextStyle(color: p.textoSuave, fontSize: 10.5)),
          ),
        ],
      ),
    );
  }
}
