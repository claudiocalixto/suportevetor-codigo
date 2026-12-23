// CadenaTech: desenhar na tela do cliente (como o quadro do AnyDesk).
//
// O botao "Desenhar na tela" da barra do acesso abre uma barra de ferramentas a esquerda: ponteiro (volta a mexer
// no computador sem apagar o desenho), caneta, linha, retangulo, retangulo cheio, circulo, circulo cheio, seta,
// borracha, cor, apagar tudo e fechar (fechar tambem apaga). Com uma ferramenta de desenho escolhida, o mouse nao
// vai para o cliente: o traco e mandado ao cliente pela sessao (session_set_common "cadena-desenho"), que o
// mostra numa janela transparente por cima de tudo (cadena_desenho.rs). Os pontos vao nas coordenadas da tela do
// cliente, as mesmas do mouse, e o Console desenha a mesma coisa por cima da imagem (sem esperar o video).
//
// So clientes Windows desenham; os outros (e Clientes antigos, ate 1.1.6) ignoram a mensagem.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

enum _Ferramenta { ponteiro, caneta, linha, ret, retc, circ, circc, seta, borracha }

const _cores = <Color>[
  Color(0xFFE53935), // vermelho
  Color(0xFFFDD835), // amarelo
  Color(0xFF43A047), // verde
  Color(0xFF1E88E5), // azul
  Color(0xFF8E24AA), // roxo
  Color(0xFFFB8C00), // laranja
  Color(0xFF212121), // preto
  Color(0xFFFFFFFF), // branco
];

class _Forma {
  final int id;
  final String tipo;
  final Color cor;
  final double espessura;
  final List<double> p; // x, y, x, y... na tela do cliente
  _Forma(this.id, this.tipo, this.cor, this.espessura, this.p);

  String json() => jsonEncode({
        'a': 'f',
        'i': id,
        't': tipo,
        'c': cor.value,
        'l': espessura.round(),
        'p': p.map((v) => v.round()).toList(),
      });
}

class _Estado {
  final FFI ffi;
  _Estado(this.ffi);

  final aberto = false.obs;
  final ferramenta = _Ferramenta.caneta.obs;
  final cor = _cores[0].obs;
  final paleta = false.obs;
  final posicao = const Offset(12, 56).obs;
  final versao = ValueNotifier<int>(0);
  final formas = <_Forma>[];
  _Forma? atual;
  int _proximo = 1;
  _Forma? _aEnviar;
  Timer? _timer;

  void mudou() => versao.value++;

  bool _avisouFalha = false;

  void _mandar(String json) {
    bind
        .sessionSetCommon(
            sessionId: ffi.sessionId, key: 'cadena-desenho', value: json)
        .catchError((Object erro) {
      debugPrint('CadenaTech: falha ao enviar o desenho: $erro');
      if (!_avisouFalha) {
        _avisouFalha = true;
        showToast('Falha ao enviar o desenho: $erro');
      }
    });
  }

  // Durante o traco manda no maximo a cada 40 ms; no fim manda na hora
  void enviar(_Forma f, {bool agora = false}) {
    _aEnviar = f;
    if (agora) {
      _timer?.cancel();
      _timer = null;
      _mandar(f.json());
      _aEnviar = null;
      return;
    }
    _timer ??= Timer(const Duration(milliseconds: 40), () {
      _timer = null;
      final x = _aEnviar;
      _aEnviar = null;
      if (x != null) _mandar(x.json());
    });
  }

  void apagar(_Forma f) {
    formas.remove(f);
    _mandar(jsonEncode({'a': 'r', 'i': f.id}));
    mudou();
  }

  void limpar() {
    _timer?.cancel();
    _timer = null;
    _aEnviar = null;
    atual = null;
    if (formas.isNotEmpty) {
      formas.clear();
    }
    _mandar('{"a":"l"}');
    mudou();
  }

  double get escala {
    final s = ffi.canvasModel.scale;
    return s > 0 ? s : 1.0;
  }

  // Espessura na tela do cliente: 4 px numa tela Full HD, mais grossa em telas maiores
  double get espessura {
    final h = ffi.ffiModel.rect?.height ?? 1080;
    return math.max(3, (h / 270).roundToDouble());
  }

  // Ponto da janela do Console -> tela do cliente (o mesmo calculo do mouse)
  math.Point? remoto(Offset global) => ffi.inputModel.handlePointerDevicePos(
      kPointerEventKindTouch, global.dx, global.dy, false, kMouseEventTypeDown);

  // Tela do cliente -> janela do Console (o inverso do calculo do mouse)
  Offset? global(double rx, double ry) {
    final rect = ffi.ffiModel.rect;
    if (rect == null) return null;
    final c = CanvasCoords.fromCanvasModel(ffi.canvasModel);
    final iw = rect.width * c.scale;
    final ih = rect.height * c.scale;
    var x = (rx - rect.left) * c.scale;
    var y = (ry - rect.top) * c.scale;
    if (c.scrollStyle != ScrollStyle.scrollauto) {
      x -= iw * c.scrollX;
      y -= ih * c.scrollY;
      if (c.size.width > iw) x += (c.size.width - iw) / 2;
      if (c.size.height > ih) y += (c.size.height - ih) / 2;
    } else {
      x += c.x;
      y += c.y;
    }
    return Offset(x + CanvasModel.leftToEdge, y + CanvasModel.topToEdge);
  }
}

final _estados = Expando<_Estado>();
_Estado _de(FFI ffi) => _estados[ffi] ??= _Estado(ffi);

bool cadenaDesenhoAberto(FFI ffi) => _de(ffi).aberto.value;

// Botao da barra do acesso: abre a barra de ferramentas; com ela aberta, fecha e apaga o desenho
void cadenaDesenhoAlternar(FFI ffi) {
  final e = _de(ffi);
  if (e.aberto.value) {
    e.limpar();
    e.aberto.value = false;
    return;
  }
  final plataforma = ffi.ffiModel.pi.platform;
  if (plataforma.isNotEmpty && plataforma != kPeerPlatformWindows) {
    showToast('O desenho na tela funciona só com clientes Windows');
    return;
  }
  e.ferramenta.value = _Ferramenta.caneta;
  e.paleta.value = false;
  e.aberto.value = true;
}

// Camada por cima da imagem do acesso (fica no Stack da tela remota)
Widget cadenaDesenhoCamada(FFI ffi) {
  final e = _de(ffi);
  return Positioned.fill(
      child: Obx(() => e.aberto.value ? _Camada(e) : const SizedBox.shrink()));
}

class _Camada extends StatefulWidget {
  final _Estado e;
  const _Camada(this.e);

  @override
  State<_Camada> createState() => _CamadaState();
}

class _CamadaState extends State<_Camada> {
  final _chave = GlobalKey();
  _Estado get e => widget.e;

  static String _tipo(_Ferramenta f) => f.name;

  void _inicio(PointerDownEvent ev) {
    if (ev.buttons != kPrimaryButton) return;
    e.paleta.value = false;
    final r = e.remoto(ev.position);
    if (r == null) return;
    final f = e.ferramenta.value;
    if (f == _Ferramenta.borracha) {
      _apagarEm(r);
      return;
    }
    final x = r.x.toDouble(), y = r.y.toDouble();
    e.atual = _Forma(e._proximo++, _tipo(f), e.cor.value, e.espessura,
        f == _Ferramenta.caneta ? [x, y] : [x, y, x, y]);
    e.mudou();
  }

  void _movendo(PointerMoveEvent ev) {
    final r = e.remoto(ev.position);
    if (r == null) return;
    if (e.ferramenta.value == _Ferramenta.borracha) {
      if (ev.buttons == kPrimaryButton) _apagarEm(r);
      return;
    }
    final a = e.atual;
    if (a == null) return;
    final x = r.x.toDouble(), y = r.y.toDouble();
    if (a.tipo == 'caneta') {
      final n = a.p.length;
      final dx = x - a.p[n - 2], dy = y - a.p[n - 1];
      if (dx * dx + dy * dy < 4) return;
      a.p.addAll([x, y]);
    } else {
      a.p[2] = x;
      a.p[3] = y;
    }
    e.enviar(a);
    e.mudou();
  }

  void _fim(PointerEvent ev) {
    final a = e.atual;
    e.atual = null;
    if (a == null) return;
    if (a.tipo != 'caneta') {
      final dx = a.p[2] - a.p[0], dy = a.p[3] - a.p[1];
      // Clique sem arrastar: nao vira forma
      if (dx * dx + dy * dy < 9) {
        e.mudou();
        return;
      }
    }
    e.formas.add(a);
    e.enviar(a, agora: true);
    e.mudou();
  }

  void _apagarEm(math.Point r) {
    final tol = 8 / e.escala;
    final x = r.x.toDouble(), y = r.y.toDouble();
    for (final f in e.formas.reversed.toList()) {
      if (_acerta(f, x, y, tol + f.espessura / 2)) {
        e.apagar(f);
        return;
      }
    }
  }

  static double _distSeg(
      double px, double py, double ax, double ay, double bx, double by) {
    final dx = bx - ax, dy = by - ay;
    final l2 = dx * dx + dy * dy;
    var t = l2 == 0 ? 0.0 : ((px - ax) * dx + (py - ay) * dy) / l2;
    t = t.clamp(0.0, 1.0);
    final qx = ax + t * dx - px, qy = ay + t * dy - py;
    return math.sqrt(qx * qx + qy * qy);
  }

  static bool _acerta(_Forma f, double x, double y, double tol) {
    final p = f.p;
    switch (f.tipo) {
      case 'caneta':
        if (p.length == 2) {
          return _distSeg(x, y, p[0], p[1], p[0], p[1]) <= tol;
        }
        for (var i = 0; i + 3 < p.length; i += 2) {
          if (_distSeg(x, y, p[i], p[i + 1], p[i + 2], p[i + 3]) <= tol) {
            return true;
          }
        }
        return false;
      case 'linha':
      case 'seta':
        return _distSeg(x, y, p[0], p[1], p[2], p[3]) <= tol;
      default:
        final l = math.min(p[0], p[2]), r = math.max(p[0], p[2]);
        final t = math.min(p[1], p[3]), b = math.max(p[1], p[3]);
        final cheio = f.tipo == 'retc' || f.tipo == 'circc';
        if (f.tipo.startsWith('ret')) {
          final fora =
              x < l - tol || x > r + tol || y < t - tol || y > b + tol;
          if (fora) return false;
          if (cheio) return true;
          return x < l + tol || x > r - tol || y < t + tol || y > b - tol;
        }
        final cx = (l + r) / 2, cy = (t + b) / 2;
        final rx = math.max((r - l) / 2, 1.0), ry = math.max((b - t) / 2, 1.0);
        final d = math.sqrt(math.pow((x - cx) / rx, 2) + math.pow((y - cy) / ry, 2));
        if (cheio && d <= 1) return true;
        return (d - 1).abs() * math.min(rx, ry) <= tol;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final desenhando = e.ferramenta.value != _Ferramenta.ponteiro;
      return Stack(key: _chave, children: [
        // A camada so pega o mouse com uma ferramenta de desenho; no ponteiro o mouse vai para o cliente
        if (desenhando)
          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _inicio,
              onPointerMove: _movendo,
              onPointerUp: _fim,
              onPointerCancel: _fim,
              child: MouseRegion(
                cursor: e.ferramenta.value == _Ferramenta.borracha
                    ? SystemMouseCursors.click
                    : SystemMouseCursors.precise,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(painter: _Pintor(e, _chave)),
          ),
        ),
        Positioned(
          left: e.posicao.value.dx,
          top: e.posicao.value.dy,
          child: _Painel(e),
        ),
      ]);
    });
  }
}

class _Pintor extends CustomPainter {
  final _Estado e;
  final GlobalKey chave;
  _Pintor(this.e, this.chave)
      : super(repaint: Listenable.merge([e.versao, e.ffi.canvasModel]));

  @override
  void paint(Canvas canvas, Size size) {
    final box = chave.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return;
    final origem = box.localToGlobal(Offset.zero);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final todas = [...e.formas, if (e.atual != null) e.atual!];
    for (final f in todas) {
      _forma(canvas, f, origem);
    }
    canvas.restore();
  }

  void _forma(Canvas canvas, _Forma f, Offset origem) {
    final pts = <Offset>[];
    for (var i = 0; i + 1 < f.p.length; i += 2) {
      final g = e.global(f.p[i], f.p[i + 1]);
      if (g == null) return;
      pts.add(g - origem);
    }
    if (pts.isEmpty) return;
    final traco = Paint()
      ..color = f.cor
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.5, f.espessura * e.escala)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final a = pts.first, b = pts.last;
    switch (f.tipo) {
      case 'caneta':
        final path = Path()..moveTo(a.dx, a.dy);
        if (pts.length == 1) path.lineTo(a.dx + 0.1, a.dy + 0.1);
        for (final p in pts.skip(1)) {
          path.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(path, traco);
        break;
      case 'linha':
      case 'seta':
        canvas.drawLine(a, b, traco);
        if (f.tipo == 'seta') {
          final ang = math.atan2(b.dy - a.dy, b.dx - a.dx);
          final tam = math.max(16.0, f.espessura * 4) * e.escala;
          for (final d in [2.6, -2.6]) {
            canvas.drawLine(
                b,
                Offset(b.dx + tam * math.cos(ang + d),
                    b.dy + tam * math.sin(ang + d)),
                traco);
          }
        }
        break;
      default:
        final r = Rect.fromPoints(a, b);
        final cheio = f.tipo == 'retc' || f.tipo == 'circc';
        final fundo = Paint()
          ..color = f.cor.withAlpha(90)
          ..style = PaintingStyle.fill;
        if (f.tipo.startsWith('ret')) {
          if (cheio) canvas.drawRect(r, fundo);
          canvas.drawRect(r, traco);
        } else {
          if (cheio) canvas.drawOval(r, fundo);
          canvas.drawOval(r, traco);
        }
    }
  }

  @override
  bool shouldRepaint(covariant _Pintor old) => true;
}

// Barra de ferramentas (arrastavel pela alca)
class _Painel extends StatelessWidget {
  static const _foco = Color(0x14000000);
  static const _toque = Color(0x22000000);
  final _Estado e;
  const _Painel(this.e);

  Widget _botao(String dica, Widget icone, VoidCallback aoClicar,
      {bool marcado = false}) {
    return Tooltip(
      message: dica,
      waitDuration: const Duration(milliseconds: 400),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        // Cores fixas: a barra e sempre clara. As do tema escuro (navegador ou Windows escuro) sao quase pretas e
        // opacas e cobriam o icone no foco
        hoverColor: _foco,
        focusColor: _foco,
        highlightColor: _toque,
        splashColor: _toque,
        onTap: aoClicar,
        child: Container(
          width: 38,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: marcado ? const Color(0xFFD6D6D6) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: icone,
        ),
      ),
    );
  }

  Widget _ferramenta(_Ferramenta f, String dica, Widget icone) {
    return _botao(dica, icone, () {
      e.paleta.value = false;
      e.ferramenta.value = f;
    }, marcado: e.ferramenta.value == f);
  }

  @override
  Widget build(BuildContext context) {
    const c = Color(0xFF2B2B2B);
    Icon ic(IconData d) => Icon(d, size: 22, color: c);
    return Obx(() => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Material(
              color: const Color(0xFFF4F4F4),
              elevation: 6,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  _ferramenta(_Ferramenta.ponteiro,
                      'Ponteiro (mexer no computador)', ic(Icons.near_me)),
                  _ferramenta(_Ferramenta.caneta, 'Caneta', ic(Icons.edit)),
                  _ferramenta(_Ferramenta.linha, 'Linha',
                      Transform.rotate(angle: -math.pi / 4, child: ic(Icons.horizontal_rule))),
                  _ferramenta(_Ferramenta.ret, 'Retângulo', ic(Icons.crop_square)),
                  _ferramenta(_Ferramenta.retc, 'Retângulo cheio', ic(Icons.square)),
                  _ferramenta(_Ferramenta.circ, 'Círculo', ic(Icons.circle_outlined)),
                  _ferramenta(_Ferramenta.circc, 'Círculo cheio', ic(Icons.circle)),
                  _ferramenta(_Ferramenta.seta, 'Seta', ic(Icons.call_made)),
                  _ferramenta(_Ferramenta.borracha, 'Borracha (clique no desenho)',
                      const CustomPaint(size: Size(22, 22), painter: _IconeBorracha())),
                  _botao(
                      'Cor',
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: e.cor.value,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.black26),
                        ),
                      ),
                      () => e.paleta.value = !e.paleta.value,
                      marcado: e.paleta.value),
                  _botao('Apagar tudo', ic(Icons.delete_outline), e.limpar),
                  const SizedBox(height: 4),
                  // Alca para arrastar a barra
                  MouseRegion(
                    cursor: SystemMouseCursors.move,
                    child: GestureDetector(
                      onPanUpdate: (d) {
                        final p = e.posicao.value + d.delta;
                        e.posicao.value = Offset(math.max(0, p.dx), math.max(0, p.dy));
                      },
                      child: Container(
                        width: 38,
                        height: 14,
                        alignment: Alignment.center,
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Container(width: 22, height: 2, color: Colors.black38),
                          const SizedBox(height: 3),
                          Container(width: 22, height: 2, color: Colors.black38),
                        ]),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  _botao('Fechar e apagar o desenho', ic(Icons.close),
                      () => cadenaDesenhoAlternar(e.ffi)),
                ]),
              ),
            ),
            if (e.paleta.value)
              Padding(
                padding: const EdgeInsets.only(left: 6, top: 330),
                child: Material(
                  color: const Color(0xFFF4F4F4),
                  elevation: 6,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: _cores
                          .map((cor) => InkWell(
                                borderRadius: BorderRadius.circular(14),
                                hoverColor: _foco,
                                focusColor: _foco,
                                highlightColor: _toque,
                                splashColor: _toque,
                                onTap: () {
                                  e.cor.value = cor;
                                  e.paleta.value = false;
                                  if (e.ferramenta.value == _Ferramenta.ponteiro ||
                                      e.ferramenta.value == _Ferramenta.borracha) {
                                    e.ferramenta.value = _Ferramenta.caneta;
                                  }
                                },
                                child: Container(
                                  width: 24,
                                  height: 24,
                                  margin: const EdgeInsets.all(3),
                                  decoration: BoxDecoration(
                                    color: cor,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                        color: e.cor.value == cor
                                            ? Colors.black87
                                            : Colors.black26,
                                        width: e.cor.value == cor ? 2.5 : 1),
                                  ),
                                ),
                              ))
                          .toList(),
                    ),
                  ),
                ),
              ),
          ],
        ));
  }
}

class _IconeBorracha extends CustomPainter {
  const _IconeBorracha();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(-math.pi / 4);
    final r = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: 18, height: 10),
        const Radius.circular(2));
    final linha = Paint()
      ..color = const Color(0xFF2B2B2B)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    canvas.drawRRect(r, linha);
    canvas.drawRect(
        const Rect.fromLTWH(-9, -5, 7, 10), Paint()..color = const Color(0xFF2B2B2B));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}
