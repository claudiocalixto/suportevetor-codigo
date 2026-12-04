// CadenaTech: desenho do tecnico na tela do cliente (como o quadro do AnyDesk).
//
// O Console envia cada forma como um JSON na mensagem cadena_desenho (message.proto, campo 900):
//   {"a":"f","i":7,"t":"caneta","c":4294198070,"l":4,"p":[x1,y1,x2,y2,...]}  forma nova ou atualizada (mesmo i)
//   {"a":"r","i":7}                                                          apaga uma forma
//   {"a":"l"}                                                                apaga todas
// Tipos: caneta, linha, seta, ret, retc (cheio), circ, circc (cheio). Os pontos estao nas coordenadas da tela do
// cliente, as mesmas do mouse. c = cor ARGB, l = espessura em pixels.
//
// No cliente o desenho aparece na janela transparente que o RustDesk ja usa para mostrar o cursor do tecnico
// (src/whiteboard): fica por cima de tudo e nao pega cliques, entao o cliente continua usando o computador. Cada
// acesso tem as suas formas; ao fechar o acesso elas somem. So no Windows 10 ou mais novo.

#[cfg(target_os = "windows")]
use crate::whiteboard;
#[cfg(target_os = "windows")]
use hbb_common::log;
#[cfg(target_os = "windows")]
use std::{collections::HashMap, sync::Mutex};

#[cfg(target_os = "windows")]
const MAX_JSON: usize = 512 * 1024;
#[cfg(target_os = "windows")]
const MAX_FORMAS: usize = 1000;

// Formas de cada acesso, para mandar de novo enquanto a janela transparente ainda esta abrindo (o que chega antes
// dela ficar pronta se perde)
#[cfg(target_os = "windows")]
lazy_static::lazy_static! {
    static ref ACESSOS: Mutex<HashMap<i32, Vec<(i64, String)>>> = Default::default();
}

#[cfg(target_os = "windows")]
fn chave(conn: i32) -> String {
    format!("{}-cadena-desenho", conn)
}

#[cfg(target_os = "windows")]
fn reenviar(conn: i32) {
    let formas = match ACESSOS.lock().unwrap().get(&conn) {
        Some(f) => f.iter().map(|(_, j)| j.clone()).collect::<Vec<_>>(),
        None => return,
    };
    let k = chave(conn);
    whiteboard::update_whiteboard(k.clone(), whiteboard::CustomEvent::Desenho(r#"{"a":"l"}"#.to_owned()));
    for j in formas {
        whiteboard::update_whiteboard(k.clone(), whiteboard::CustomEvent::Desenho(j));
    }
}

// Para o log: as primeiras mensagens e depois uma a cada 100
fn registrar(contador: &std::sync::atomic::AtomicUsize) -> Option<usize> {
    let n = contador.fetch_add(1, std::sync::atomic::Ordering::Relaxed) + 1;
    (n <= 5 || n % 100 == 0).then_some(n)
}

#[allow(unused_variables)]
pub fn receber(conn: i32, json: String) {
    static RECEBIDAS: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
    if let Some(n) = registrar(&RECEBIDAS) {
        hbb_common::log::info!("CadenaTech: desenho recebido (acesso {}, {} bytes, n {})", conn, json.len(), n);
    }
    #[cfg(target_os = "windows")]
    {
        if json.len() > MAX_JSON {
            log::warn!("CadenaTech: desenho ignorado, {} bytes", json.len());
            return;
        }
        if !crate::platform::windows::is_win_10_or_greater() {
            log::warn!("CadenaTech: desenho ignorado, Windows anterior ao 10");
            return;
        }
        let Ok(v) = serde_json::from_str::<serde_json::Value>(&json) else {
            log::warn!("CadenaTech: desenho ignorado, JSON invalido: {:.200}", json);
            return;
        };
        let acao = v["a"].as_str().unwrap_or("");
        let id = v["i"].as_i64().unwrap_or(0);
        let novo;
        {
            let mut acessos = ACESSOS.lock().unwrap();
            novo = !acessos.contains_key(&conn);
            let formas = acessos.entry(conn).or_default();
            match acao {
                "f" => {
                    if let Some(f) = formas.iter_mut().find(|(i, _)| *i == id) {
                        f.1 = json.clone();
                    } else if formas.len() < MAX_FORMAS {
                        formas.push((id, json.clone()));
                    } else {
                        return;
                    }
                }
                "r" => formas.retain(|(i, _)| *i != id),
                "l" => formas.clear(),
                _ => {
                    log::warn!("CadenaTech: desenho ignorado, acao {:?}", acao);
                    return;
                }
            }
        }
        let k = chave(conn);
        if novo {
            log::info!("CadenaTech: desenho na tela iniciado (acesso {})", conn);
            whiteboard::register_whiteboard(k.clone());
            std::thread::spawn(move || {
                for ms in [1200u64, 2500, 5000] {
                    std::thread::sleep(std::time::Duration::from_millis(ms));
                    reenviar(conn);
                }
            });
        }
        whiteboard::update_whiteboard(k, whiteboard::CustomEvent::Desenho(json));
    }
}

#[allow(unused_variables)]
// Lado do Console (flutter_ffi.rs, session_set_common "cadena-desenho"): so o log do envio
pub fn registrar_envio(peer: &str, bytes: usize, tem_conexao: bool) {
    static ENVIADAS: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
    if let Some(n) = registrar(&ENVIADAS) {
        hbb_common::log::info!(
            "CadenaTech: desenho enviado para {} ({} bytes, n {}, conexao {})",
            peer,
            bytes,
            n,
            if tem_conexao { "ok" } else { "AUSENTE" }
        );
    }
}

#[allow(unused_variables)]
pub fn encerrar(conn: i32) {
    #[cfg(target_os = "windows")]
    if ACESSOS.lock().unwrap().remove(&conn).is_some() {
        whiteboard::unregister_whiteboard(chave(conn));
    }
}

// ---- desenho na janela transparente (processo --whiteboard) ----

#[cfg(target_os = "windows")]
#[derive(serde_derive::Deserialize)]
struct Forma {
    #[serde(default)]
    i: i64,
    #[serde(default)]
    t: String,
    #[serde(default)]
    c: u32,
    #[serde(default)]
    l: f32,
    #[serde(default)]
    p: Vec<f32>,
}

#[cfg(target_os = "windows")]
#[derive(serde_derive::Deserialize)]
struct Evento {
    #[serde(default)]
    a: String,
    #[serde(default)]
    i: i64,
}

#[cfg(target_os = "windows")]
pub struct Quadro {
    origem: (f32, f32),
    acessos: HashMap<String, Vec<Forma>>,
}

#[cfg(target_os = "windows")]
impl Quadro {
    // origem = canto de cima a esquerda da janela (o das telas juntas), para tirar dos pontos
    pub fn novo(origem: (f32, f32)) -> Self {
        Self {
            origem,
            acessos: HashMap::new(),
        }
    }

    pub fn receber(&mut self, k: &str, json: &str) {
        let Ok(e) = serde_json::from_str::<Evento>(json) else {
            return;
        };
        let formas = self.acessos.entry(k.to_owned()).or_default();
        match e.a.as_str() {
            "f" => {
                let Ok(f) = serde_json::from_str::<Forma>(json) else {
                    return;
                };
                if let Some(x) = formas.iter_mut().find(|x| x.i == f.i) {
                    *x = f;
                } else {
                    formas.push(f);
                }
            }
            "r" => formas.retain(|x| x.i != e.i),
            "l" => formas.clear(),
            _ => {}
        }
    }

    pub fn limpar(&mut self, k: &str) {
        self.acessos.remove(k);
    }

    pub fn desenhar(&self, pixmap: &mut tiny_skia::PixmapMut) {
        for formas in self.acessos.values() {
            for f in formas {
                self.forma(pixmap, f);
            }
        }
    }

    fn forma(&self, pixmap: &mut tiny_skia::PixmapMut, f: &Forma) {
        use tiny_skia::{FillRule, LineCap, LineJoin, Paint, PathBuilder, Rect, Stroke, Transform};
        if f.p.len() < 2 {
            return;
        }
        let pts: Vec<(f32, f32)> = f
            .p
            .chunks(2)
            .filter(|c| c.len() == 2)
            .map(|c| (c[0] - self.origem.0, c[1] - self.origem.1))
            .collect();
        let (a, r, g, b) = ((f.c >> 24) as u8, (f.c >> 16) as u8, (f.c >> 8) as u8, f.c as u8);
        let mut tinta = Paint::default();
        tinta.anti_alias = true;
        // A janela e BGRA: vermelho e azul trocados (igual ao cursor em windows.rs)
        tinta.set_color_rgba8(b, g, r, if a == 0 { 255 } else { a });
        let mut traco = Stroke::default();
        traco.width = f.l.clamp(1.0, 40.0);
        traco.line_cap = LineCap::Round;
        traco.line_join = LineJoin::Round;
        let t = Transform::identity();
        let (x0, y0) = pts[0];
        let (x1, y1) = *pts.last().unwrap();
        match f.t.as_str() {
            "caneta" | "linha" | "seta" => {
                let mut pb = PathBuilder::new();
                if f.t == "caneta" {
                    pb.move_to(x0, y0);
                    if pts.len() == 1 {
                        pb.line_to(x0 + 0.1, y0 + 0.1);
                    }
                    for &(x, y) in &pts[1..] {
                        pb.line_to(x, y);
                    }
                } else {
                    pb.move_to(x0, y0);
                    pb.line_to(x1, y1);
                    if f.t == "seta" {
                        let ang = (y1 - y0).atan2(x1 - x0);
                        let tam = (traco.width * 4.0).max(16.0);
                        for d in [2.6f32, -2.6f32] {
                            pb.move_to(x1, y1);
                            pb.line_to(x1 + tam * (ang + d).cos(), y1 + tam * (ang + d).sin());
                        }
                    }
                }
                if let Some(path) = pb.finish() {
                    pixmap.stroke_path(&path, &tinta, &traco, t, None);
                }
            }
            "ret" | "retc" | "circ" | "circc" => {
                let Some(rect) = Rect::from_ltrb(x0.min(x1), y0.min(y1), x0.max(x1).max(x0.min(x1) + 1.0), y0.max(y1).max(y0.min(y1) + 1.0))
                else {
                    return;
                };
                let path = if f.t.starts_with("ret") {
                    Some(PathBuilder::from_rect(rect))
                } else {
                    PathBuilder::from_oval(rect)
                };
                let Some(path) = path else {
                    return;
                };
                if f.t == "retc" || f.t == "circc" {
                    // Cheio: fundo meio transparente (marca sem esconder o que esta embaixo) e a borda inteira
                    let mut fundo = tinta.clone();
                    fundo.set_color_rgba8(b, g, r, 90);
                    pixmap.fill_path(&path, &fundo, FillRule::Winding, t, None);
                }
                pixmap.stroke_path(&path, &tinta, &traco, t, None);
            }
            _ => {}
        }
    }
}
