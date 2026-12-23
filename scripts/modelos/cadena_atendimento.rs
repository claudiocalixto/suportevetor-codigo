// CadenaTech: link do atendimento pelo navegador. A pagina do cliente (/a/<codigo> na API) abre o programa com
// <app>://atendimento/<codigo>. O processo que o navegador abre dispara outro, sem janela
// (--cadena-atendimento <codigo>), que manda o ID deste computador para a API configurada no programa
// (POST /api/cadena/atendimento/<codigo>/programa). A API entrega o ID ao tecnico (botao "Conectar agora") e avisa a
// pagina. Vai so para a API do programa (api-server), nunca para um endereco que venha no link. O ID nao e segredo:
// o acesso continua pedindo a aprovacao do cliente.
//
// Feito aqui, e nao na janela (Flutter): quando a janela do suporte ja esta aberta, o navegador (sem administrador)
// entrega o link a ela por WM_COPYDATA, e o Windows descarta a mensagem se a janela roda como administrador (o
// instalador a abre assim). O ID nunca saia e nada ficava registrado (visto em 2026-12-08). Aqui o envio nao depende
// da janela e fica no log do programa (pasta log\cadena-atendimento).
// Copiado pelo 2_marca.ps1 para src/cadena_atendimento.rs
use hbb_common::{log, tokio, ResultType};
use std::time::Duration;

// -- puro (sem dependencias: da para testar so este trecho com rustc --test) --
/// Codigo do atendimento no link <prefixo>atendimento/<32 hex>[/] (prefixo = "<app>://"), em minusculas
pub fn codigo_do_link(arg: &str, prefixo: &str) -> Option<String> {
    let arg = arg.trim();
    if arg.len() < prefixo.len() || !arg[..prefixo.len()].eq_ignore_ascii_case(prefixo) {
        return None;
    }
    let resto = arg[prefixo.len()..].strip_prefix("atendimento/")?;
    let codigo = resto.trim_end_matches('/');
    if codigo_valido(codigo) {
        Some(codigo.to_ascii_lowercase())
    } else {
        None
    }
}

pub fn codigo_valido(codigo: &str) -> bool {
    codigo.len() == 32 && codigo.chars().all(|c| c.is_ascii_hexdigit())
}

/// ID do suporte: so digitos, de 6 a 10
pub fn id_valido(id: &str) -> bool {
    (6..=10).contains(&id.len()) && id.chars().all(|c| c.is_ascii_digit())
}

/// Respostas que encerram as tentativas: deu certo (200) ou nao adianta repetir (ID ruim, link apagado ou vencido)
pub fn resposta_final(status: u16) -> bool {
    matches!(status, 200 | 400 | 404 | 410)
}
// -- fim puro --

/// Chamado com os argumentos do processo: se for o link do atendimento, dispara o envio do ID em outro processo.
/// Este segue normal (abre a janela ou a traz para a frente) e pode terminar logo, por isso o envio nao fica nele
pub fn ao_abrir(args: &[String]) {
    if args.len() != 1 {
        return;
    }
    if let Some(codigo) = codigo_do_link(&args[0], &crate::get_uri_prefix()) {
        log::info!("CadenaTech: link do atendimento recebido, mandando o ID ao tecnico");
        if let Err(e) = crate::run_me(vec!["--cadena-atendimento", &codigo]) {
            log::error!("CadenaTech: nao foi possivel mandar o ID ao atendimento: {}", e);
        }
    }
}

#[tokio::main(flavor = "current_thread")]
async fn postar(url: String, corpo: String) -> ResultType<(u16, String)> {
    crate::post_request_with_status(url, corpo, "").await
}

/// --cadena-atendimento <codigo>: manda o ID ao tecnico. Logo depois de instalar, o servico (que tem o ID) pode
/// demorar a responder: tenta por cerca de 1 minuto. O ID vem so do servico, nunca de uma configuracao local
pub fn mandar_id(codigo: &str) {
    if !codigo_valido(codigo) {
        log::error!("CadenaTech: codigo do atendimento invalido");
        return;
    }
    let codigo = codigo.to_ascii_lowercase();
    for tentativa in 1..=20 {
        let id = match crate::ipc::get_config("id") {
            Ok(Some(v)) => v.trim().to_owned(),
            _ => String::new(),
        };
        let api = crate::ui_interface::get_api_server();
        let api = api.trim().trim_end_matches('/');
        if !id_valido(&id) || !api.starts_with("http") {
            log::info!(
                "CadenaTech: tentativa {}: aguardando o ID do servico ({}) e o endereco da API ({})",
                tentativa,
                if id.is_empty() { "sem ID" } else { "ID fora do padrao" },
                if api.is_empty() { "vazio" } else { api }
            );
        } else {
            let url = format!("{}/api/cadena/atendimento/{}/programa", api, codigo);
            match postar(url, serde_json::json!({ "id": id }).to_string()) {
                Ok((status, _)) if resposta_final(status) => {
                    log::info!("CadenaTech: ID {} mandado ao atendimento (HTTP {})", id, status);
                    return;
                }
                Ok((status, corpo)) => {
                    let corpo: String = corpo.chars().take(200).collect();
                    log::warn!("CadenaTech: tentativa {}: a API respondeu HTTP {}: {}", tentativa, status, corpo);
                }
                Err(e) => log::warn!("CadenaTech: tentativa {}: falha ao falar com {}: {}", tentativa, api, e),
            }
        }
        std::thread::sleep(Duration::from_secs(3));
    }
    log::error!("CadenaTech: o ID nao foi mandado ao atendimento depois de 20 tentativas");
}
