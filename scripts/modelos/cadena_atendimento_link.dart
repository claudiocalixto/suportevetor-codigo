// CadenaTech: link do atendimento pelo navegador. A pagina do cliente (/a/<codigo> na API) abre o programa com
// <app>://atendimento/<codigo>; o programa manda o proprio ID para a API (POST /api/cadena/atendimento/<codigo>/programa),
// que o entrega ao tecnico (botao "Conectar agora") e avisa a pagina. Vai so para a API configurada no programa
// (api-server), nunca para um endereco que venha no link. O ID nao e segredo: o acesso continua pedindo a aprovacao.
// Copiado pelo 2_marca.ps1 para flutter/lib/common/cadena_atendimento_link.dart; chamado no urlLinkToCmdArgs (common.dart).
// O envio daqui vale so no Mac: no Windows e no Linux quem manda o ID e o Rust (src/cadena_atendimento.rs), porque a
// janela pode nao receber o link (aberta como administrador, o Windows descarta a entrega)
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:http/http.dart' as http;

final _codigoValido = RegExp(r'^[0-9a-f]{32}$', caseSensitive: false);
final _idValido = RegExp(r'^\d{6,10}$');
String? _enviando;

/// Codigo do atendimento no link (<app>://atendimento/<codigo>), ou null se o link nao for desse tipo
String? cadenaCodigoAtendimento(Uri uri) {
  if (uri.authority != 'atendimento') return null;
  final partes = uri.pathSegments.where((p) => p.isNotEmpty).toList();
  if (partes.length != 1 || !_codigoValido.hasMatch(partes[0])) return null;
  return partes[0].toLowerCase();
}

/// Manda o ID deste computador ao tecnico do atendimento. Logo depois de instalar, o ID e o servico podem demorar uns
/// segundos: tenta por cerca de 1 minuto. Link vencido ou encerrado (404/410) para na hora
Future<void> cadenaMandarIdAoAtendimento(String codigo) async {
  if (_enviando == codigo) return;
  _enviando = codigo;
  try {
    for (var tentativa = 0; tentativa < 20; tentativa++) {
      final id = (await bind.mainGetMyId()).trim();
      var api = (await bind.mainGetApiServer()).trim();
      while (api.endsWith('/')) {
        api = api.substring(0, api.length - 1);
      }
      if (_idValido.hasMatch(id) && api.startsWith('http')) {
        try {
          final r = await http
              .post(Uri.parse('$api/api/cadena/atendimento/$codigo/programa'),
                  headers: {'Content-Type': 'application/json'},
                  body: jsonEncode({'id': id}))
              .timeout(const Duration(seconds: 15));
          if (r.statusCode == 200 || r.statusCode == 400 || r.statusCode == 404 || r.statusCode == 410) {
            debugPrint('CadenaTech: ID mandado ao atendimento (${r.statusCode})');
            return;
          }
        } catch (e) {
          debugPrint('CadenaTech: ID ao atendimento falhou: $e');
        }
      }
      await Future.delayed(const Duration(seconds: 3));
    }
  } finally {
    _enviando = null;
  }
}
