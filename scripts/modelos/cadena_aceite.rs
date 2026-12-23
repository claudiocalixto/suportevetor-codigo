// CadenaTech: aceite unico. O primeiro "Aceitar" do cliente vale para a transferencia de arquivos e para a reconexao
// (queda ou reinicio) do mesmo tecnico, enquanto houver acesso dele aberto e por CADENA_ACEITE_PRAZO_S depois.
//
// No aceite o Cliente gera uma chave, grava-a presa ao ID do tecnico (opcao cadena-aceites: "id|chave|ate;...") e
// manda ao tecnico h1 = sha256(chave + sal) na mensagem cadena_aceite (message.proto, campo 901). O tecnico usa o h1
// como a senha da sessao; o Cliente confere com validate_password_plain(chave) e autoriza sem o clique.
// Este modulo e so a lista (puro, sem crates, testado com rustc --test); o resto fica no connection.rs (2_marca.ps1).
// Docs: docs/superpowers/specs/2026-12-15-aceite-unico-design.md
#![allow(dead_code)]

pub const CADENA_ACEITE_PRAZO_S: i64 = 600;
pub const CADENA_ACEITE_OPCAO: &str = "cadena-aceites";
// Validade maior que isso so com o relogio voltado: a entrada e descartada
const CADENA_ACEITE_MAX_S: i64 = 1800;

#[derive(Clone, Debug, PartialEq)]
pub struct Aceite {
    pub id: String,
    pub chave: String,
    pub ate: i64,
}

fn campo_valido(s: &str) -> bool {
    !s.is_empty() && !s.contains('|') && !s.contains(';')
}

/// Lista gravada na opcao, sem os vencidos, as linhas invalidas e as de validade alem do maximo
pub fn ler(opcao: &str, agora: i64) -> Vec<Aceite> {
    opcao
        .split(';')
        .filter_map(|linha| {
            let p: Vec<&str> = linha.split('|').collect();
            if p.len() != 3 || !campo_valido(p[0]) || !campo_valido(p[1]) {
                return None;
            }
            let ate = p[2].parse::<i64>().ok()?;
            if ate < agora || ate > agora + CADENA_ACEITE_MAX_S {
                return None;
            }
            Some(Aceite {
                id: p[0].to_owned(),
                chave: p[1].to_owned(),
                ate,
            })
        })
        .collect()
}

pub fn gravar(lista: &[Aceite]) -> String {
    lista
        .iter()
        .map(|a| format!("{}|{}|{}", a.id, a.chave, a.ate))
        .collect::<Vec<_>>()
        .join(";")
}

/// Chave do tecnico `id`: reaproveita a valida ou cria uma (nova_chave). Empurra a validade para agora + prazo.
/// Devolve vazio (e nao grava) com um id que quebraria o formato
pub fn emitir(
    lista: &mut Vec<Aceite>,
    id: &str,
    agora: i64,
    nova_chave: impl FnOnce() -> String,
) -> String {
    if !campo_valido(id) {
        return String::new();
    }
    lista.retain(|a| a.ate >= agora);
    let ate = agora + CADENA_ACEITE_PRAZO_S;
    if let Some(a) = lista.iter_mut().find(|a| a.id == id) {
        a.ate = a.ate.max(ate);
        return a.chave.clone();
    }
    let chave = nova_chave();
    if !campo_valido(&chave) {
        return String::new();
    }
    lista.push(Aceite {
        id: id.to_owned(),
        chave: chave.clone(),
        ate,
    });
    chave
}

pub fn chave_de(lista: &[Aceite], id: &str, agora: i64) -> Option<String> {
    lista
        .iter()
        .find(|a| a.id == id && a.ate >= agora)
        .map(|a| a.chave.clone())
}

/// Empurra a validade do `id` para agora + prazo; true se mudou
pub fn renovar(lista: &mut Vec<Aceite>, id: &str, agora: i64) -> bool {
    let ate = agora + CADENA_ACEITE_PRAZO_S;
    match lista.iter_mut().find(|a| a.id == id && a.ate >= agora) {
        Some(a) if a.ate < ate => {
            a.ate = ate;
            true
        }
        _ => false,
    }
}

pub fn revogar(lista: &mut Vec<Aceite>, id: &str) {
    lista.retain(|a| a.id != id);
}

/// Conteudo da mensagem cadena_aceite para o tecnico
pub fn aviso_json(h1_hex: &str) -> String {
    format!(
        "{{\"h1\":\"{}\",\"validade_s\":{}}}",
        h1_hex, CADENA_ACEITE_PRAZO_S
    )
}

#[cfg(test)]
mod testes {
    use super::*;

    const T: i64 = 1_765_800_000;

    #[test]
    fn emitir_cria_e_reaproveita() {
        let mut l = Vec::new();
        let c1 = emitir(&mut l, "123456", T, || "aa".to_owned());
        let c2 = emitir(&mut l, "123456", T + 100, || "bb".to_owned());
        assert_eq!(c1, "aa");
        assert_eq!(c2, "aa");
        assert_eq!(l.len(), 1);
        assert_eq!(l[0].ate, T + 100 + CADENA_ACEITE_PRAZO_S);
    }

    #[test]
    fn vencido_some() {
        let mut l = Vec::new();
        emitir(&mut l, "123456", T, || "aa".to_owned());
        let s = gravar(&l);
        assert_eq!(ler(&s, T + 599).len(), 1);
        assert!(ler(&s, T + CADENA_ACEITE_PRAZO_S + 1).is_empty());
        // vencido nao e reaproveitado
        let mut l2 = ler(&s, T);
        let c = emitir(&mut l2, "123456", T + 601, || "nova".to_owned());
        assert_eq!(c, "nova");
    }

    #[test]
    fn outro_id_nao_ve() {
        let mut l = Vec::new();
        emitir(&mut l, "web-ana", T, || "aa".to_owned());
        assert_eq!(chave_de(&l, "web-ana", T + 10), Some("aa".to_owned()));
        assert_eq!(chave_de(&l, "outro", T + 10), None);
        assert_eq!(chave_de(&l, "web-ana", T + CADENA_ACEITE_PRAZO_S + 1), None);
    }

    #[test]
    fn revogar_tira_so_o_id() {
        let mut l = Vec::new();
        emitir(&mut l, "a1", T, || "x".to_owned());
        emitir(&mut l, "b2", T, || "y".to_owned());
        revogar(&mut l, "a1");
        assert_eq!(chave_de(&l, "a1", T), None);
        assert_eq!(chave_de(&l, "b2", T), Some("y".to_owned()));
    }

    #[test]
    fn linha_invalida_e_relogio_voltado_sao_descartados() {
        let s = format!(
            "x|y|abc;a|b|99999999999;;so-um-campo;ok|k|{};|k|{}",
            T + 300,
            T + 300
        );
        let l = ler(&s, T);
        assert_eq!(l.len(), 1);
        assert_eq!(l[0].id, "ok");
        assert_eq!(ler(&gravar(&l), T), l);
    }

    #[test]
    fn id_com_separador_nao_quebra() {
        let mut l = Vec::new();
        assert_eq!(emitir(&mut l, "a|b", T, || "x".to_owned()), "");
        assert_eq!(emitir(&mut l, "a;b", T, || "x".to_owned()), "");
        assert_eq!(emitir(&mut l, "", T, || "x".to_owned()), "");
        assert!(l.is_empty());
    }

    #[test]
    fn renovar_so_quando_muda() {
        let mut l = Vec::new();
        emitir(&mut l, "a1", T, || "x".to_owned());
        assert!(!renovar(&mut l, "a1", T));
        assert!(renovar(&mut l, "a1", T + 60));
        assert_eq!(l[0].ate, T + 60 + CADENA_ACEITE_PRAZO_S);
        assert!(!renovar(&mut l, "nao-existe", T + 60));
    }

    #[test]
    fn aviso_json_formato() {
        assert_eq!(
            aviso_json("00ff"),
            format!("{{\"h1\":\"00ff\",\"validade_s\":{}}}", CADENA_ACEITE_PRAZO_S)
        );
    }
}
