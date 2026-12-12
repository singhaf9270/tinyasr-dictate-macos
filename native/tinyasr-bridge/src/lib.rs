//! Native C-ABI FFI Bridge for Telegram's TinyASR (https://github.com/dkaraush/tinyasr)
//! License: GPL-3.0-or-later
//!
//! Matched directly to upstream `tinyasr::{Models, Files, Session, Options, Event, Word}`.

use serde::Serialize;
use std::ffi::{CStr, CString};
use std::fs;
use std::os::raw::c_char;
use std::ptr;
use std::slice;
use std::time::Instant;

use tinyasr::{Event, Files, Models, Options, Session, Word};

#[derive(Serialize)]
struct WordStamp {
    word: String,
    start: f64,
    end: f64,
    join: bool,
}

#[derive(Serialize)]
struct BridgeResult {
    text: String,
    is_final: bool,
    lang: String,
    words: Vec<WordStamp>,
}

fn to_c_string(s: String) -> *mut c_char {
    CString::new(s)
        .unwrap_or_else(|_| CString::new("").unwrap())
        .into_raw()
}

unsafe fn set_err(err_out: *mut *mut c_char, msg: String) {
    if !err_out.is_null() {
        *err_out = to_c_string(msg);
    }
}

fn format_words_text(words: &[Word]) -> String {
    let mut out = String::new();
    for w in words {
        if w.text.is_empty() {
            continue;
        }
        if !out.is_empty() && !w.join {
            out.push(' ');
        }
        out.push_str(&w.text);
    }
    out
}

fn convert_words(words: &[Word]) -> Vec<WordStamp> {
    words
        .iter()
        .map(|w| WordStamp {
            word: w.text.clone(),
            start: w.start as f64,
            end: w.end as f64,
            join: w.join,
        })
        .collect()
}

pub struct TinyASRHandle {
    models: Box<Models>,
}

pub struct TinyASRStream {
    session: Session<'static>,
    committed: Vec<Word>,
    open: Vec<Word>,
    tail: Vec<Word>,
    detected_lang: String,
}

impl TinyASRStream {
    fn apply_events(&mut self, events: Vec<Event>) {
        for ev in events {
            match ev {
                Event::Commit(words) => {
                    self.committed.extend(words);
                    self.open.clear();
                    self.tail.clear();
                }
                Event::Replace(words) => {
                    self.committed = words;
                    self.open.clear();
                    self.tail.clear();
                }
                Event::Partial { open, tail } => {
                    self.open = open;
                    self.tail = tail;
                }
                Event::Language(lang) => {
                    self.detected_lang = lang;
                }
                Event::Eou { .. } => {}
            }
        }
    }

    fn snapshot(&self, is_final: bool) -> BridgeResult {
        let mut all: Vec<Word> = Vec::with_capacity(self.committed.len() + self.open.len() + self.tail.len());
        all.extend(self.committed.iter().cloned());
        if !is_final {
            all.extend(self.open.iter().cloned());
            all.extend(self.tail.iter().cloned());
        } else if all.is_empty() {
            all.extend(self.open.iter().cloned());
            all.extend(self.tail.iter().cloned());
        }

        let lang = if !self.detected_lang.is_empty() {
            self.detected_lang.clone()
        } else {
            self.session.lang().to_string()
        };

        BridgeResult {
            text: format_words_text(&all),
            is_final,
            lang,
            words: convert_words(&all),
        }
    }
}

#[no_mangle]
pub extern "C" fn tinyasr_bridge_version() -> *const c_char {
    static VERSION: &[u8] = b"1.0.0-tinyasr-simd\0";
    VERSION.as_ptr() as *const c_char
}

#[no_mangle]
pub unsafe extern "C" fn tinyasr_string_free(ptr: *mut c_char) {
    if !ptr.is_null() {
        drop(CString::from_raw(ptr));
    }
}

#[no_mangle]
pub unsafe extern "C" fn tinyasr_engine_load(
    asr_path: *const c_char,
    vad_path: *const c_char,
    para_path: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut TinyASRHandle {
    if asr_path.is_null() || vad_path.is_null() {
        set_err(err_out, "Model path or VAD path is null".to_string());
        return ptr::null_mut();
    }

    let asr_str = match CStr::from_ptr(asr_path).to_str() {
        Ok(s) => s,
        Err(e) => {
            set_err(err_out, format!("Invalid ASR path UTF-8: {}", e));
            return ptr::null_mut();
        }
    };
    let vad_str = match CStr::from_ptr(vad_path).to_str() {
        Ok(s) => s,
        Err(e) => {
            set_err(err_out, format!("Invalid VAD path UTF-8: {}", e));
            return ptr::null_mut();
        }
    };

    let asr_bytes = match fs::read(asr_str) {
        Ok(b) => b,
        Err(e) => {
            set_err(err_out, format!("Failed to read en-fa.tzf: {}", e));
            return ptr::null_mut();
        }
    };
    let vad_bytes = match fs::read(vad_str) {
        Ok(b) => b,
        Err(e) => {
            set_err(err_out, format!("Failed to read silero_vad.onnx: {}", e));
            return ptr::null_mut();
        }
    };

    let mut models = match Models::load(Files {
        asr: &asr_bytes,
        vad: &vad_bytes,
    }) {
        Ok(m) => m,
        Err(e) => {
            set_err(err_out, format!("TinyASR Models::load failed: {}", e));
            return ptr::null_mut();
        }
    };

    // Enable multi-threading on Apple Silicon cores
    let threads = std::thread::available_parallelism()
        .map(|n| n.get().clamp(2, 6))
        .unwrap_or(4);
    models.set_threads(threads);

    // Optional paragraphing model (tinypar.tpar)
    if !para_path.is_null() {
        if let Ok(para_str) = CStr::from_ptr(para_path).to_str() {
            if !para_str.is_empty() {
                if let Ok(para_bytes) = fs::read(para_str) {
                    let _ = models.set_para(Some(&para_bytes));
                }
            }
        }
    }

    Box::into_raw(Box::new(TinyASRHandle {
        models: Box::new(models),
    }))
}

#[no_mangle]
pub unsafe extern "C" fn tinyasr_engine_unload(handle: *mut TinyASRHandle) {
    if !handle.is_null() {
        drop(Box::from_raw(handle));
    }
}

#[no_mangle]
pub unsafe extern "C" fn tinyasr_stream_create(
    handle: *mut TinyASRHandle,
    langs_csv: *const c_char,
    start_lang: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut TinyASRStream {
    if handle.is_null() {
        set_err(err_out, "Engine handle is null".to_string());
        return ptr::null_mut();
    }

    // SAFETY: `TinyASRHandle.models` is boxed on the heap and outlives `TinyASRStream`
    // (guaranteed by `TinyASREngine.swift` serial queue).
    let models_ptr: *const Models = &*(*handle).models;
    let models_ref: &'static Models = &*models_ptr;

    let langs_str = if !langs_csv.is_null() {
        CStr::from_ptr(langs_csv).to_str().unwrap_or("fa,en")
    } else {
        "fa,en"
    };
    let langs_vec: Vec<&str> = langs_str
        .split(',')
        .map(|s| s.trim())
        .filter(|s| !s.is_empty())
        .collect();
    let langs_slice: &[&str] = if langs_vec.is_empty() {
        &["fa", "en"]
    } else {
        &langs_vec
    };

    let start_str = if !start_lang.is_null() {
        CStr::from_ptr(start_lang).to_str().unwrap_or("fa")
    } else {
        "fa"
    };

    let t0 = Instant::now();
    let mut opt = Options::default();
    opt.start_lang = start_str.to_string();
    opt.clock = Some(Box::new(move || t0.elapsed().as_secs_f64()));

    let session = Session::new(models_ref, langs_slice, opt);
    let initial_lang = session.lang().to_string();

    Box::into_raw(Box::new(TinyASRStream {
        session,
        committed: Vec::new(),
        open: Vec::new(),
        tail: Vec::new(),
        detected_lang: initial_lang,
    }))
}

#[no_mangle]
pub unsafe extern "C" fn tinyasr_stream_accept_pcm_f32(
    stream: *mut TinyASRStream,
    samples: *const f32,
    len: usize,
) -> *mut c_char {
    if stream.is_null() || samples.is_null() || len == 0 {
        return ptr::null_mut();
    }
    let s = &mut *stream;
    let pcm = slice::from_raw_parts(samples, len);
    let events = s.session.push(pcm);
    if events.is_empty() {
        return ptr::null_mut();
    }
    s.apply_events(events);

    let snap = s.snapshot(false);
    match serde_json::to_string(&snap) {
        Ok(json) => to_c_string(json),
        Err(_) => ptr::null_mut(),
    }
}

#[no_mangle]
pub unsafe extern "C" fn tinyasr_stream_finalize(stream: *mut TinyASRStream) -> *mut c_char {
    if stream.is_null() {
        return ptr::null_mut();
    }
    let s = &mut *stream;
    let events = s.session.finish();
    s.apply_events(events);

    let snap = s.snapshot(true);
    match serde_json::to_string(&snap) {
        Ok(json) => to_c_string(json),
        Err(_) => ptr::null_mut(),
    }
}

#[no_mangle]
pub unsafe extern "C" fn tinyasr_stream_destroy(stream: *mut TinyASRStream) {
    if !stream.is_null() {
        drop(Box::from_raw(stream));
    }
}

#[no_mangle]
pub unsafe extern "C" fn tinyasr_transcribe_pcm_f32(
    handle: *mut TinyASRHandle,
    samples: *const f32,
    len: usize,
    langs_csv: *const c_char,
    start_lang: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let stream = tinyasr_stream_create(handle, langs_csv, start_lang, err_out);
    if stream.is_null() {
        return ptr::null_mut();
    }

    let pcm = slice::from_raw_parts(samples, len);
    // Feed in 1600-sample (100ms) chunks matching real-time VAD/Zipformer2 framing
    for chunk in pcm.chunks(1600) {
        let partial = tinyasr_stream_accept_pcm_f32(stream, chunk.as_ptr(), chunk.len());
        if !partial.is_null() {
            tinyasr_string_free(partial);
        }
    }

    let final_json = tinyasr_stream_finalize(stream);
    tinyasr_stream_destroy(stream);
    final_json
}
