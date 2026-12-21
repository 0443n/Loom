use android_activity::{AndroidApp, AndroidAppWaker};
use jni::{
    EnvUnowned, JavaVM, NativeMethod, jni_sig, jni_str,
    objects::{JClass, JIntArray, JLongArray, JObject, JString, JValue},
    refs::Global,
    sys::{jboolean, jint, jlong},
};
use safer_ffi::prelude::*;
use std::{
    cell::RefCell,
    collections::VecDeque,
    ffi::c_void,
    sync::{Arc, Mutex, OnceLock},
    time::Instant,
};

thread_local! {
    static DISPATCH_TEXT: RefCell<Vec<u8>> = const { RefCell::new(Vec::new()) };
}

pub fn set_dispatch_text(text: &str) {
    DISPATCH_TEXT.with_borrow_mut(|buf| {
        buf.clear();
        buf.extend_from_slice(text.as_bytes());
    });
}

#[unsafe(no_mangle)]
pub extern "C" fn loom_android_ime_text_len() -> u32 {
    DISPATCH_TEXT.with_borrow(|buf| buf.len() as u32)
}

#[unsafe(no_mangle)]
pub extern "C" fn loom_android_ime_text_byte(index: u32) -> u8 {
    DISPATCH_TEXT.with_borrow(|buf| buf.get(index as usize).copied().unwrap_or(0))
}

pub enum ImeCommand {
    Commit {
        session: u64,
        text: String,
        cursor: i32,
        seq: u64,
        at: Instant,
    },
}

struct ImeShared {
    waker: Option<AndroidAppWaker>,
    activity: Option<Arc<Global<JObject<'static>>>>,
    active_session: u64,
    flags: u32,
    limit: usize,
    text: String,
    sel_start: usize,
    sel_end: usize,
    comp_start: i32,
    comp_end: i32,
    edit_seq: u64,
    presented_seq: u64,
    last_edit_us: u64,
    stale_rejected: u64,
    queue: VecDeque<ImeCommand>,
}

impl Default for ImeShared {
    fn default() -> Self {
        Self {
            waker: None,
            activity: None,
            active_session: 0,
            flags: 0,
            limit: 0,
            text: String::new(),
            sel_start: 0,
            sel_end: 0,
            comp_start: -1,
            comp_end: -1,
            edit_seq: 0,
            presented_seq: 0,
            last_edit_us: 0,
            stale_rejected: 0,
            queue: VecDeque::new(),
        }
    }
}

static STATE: OnceLock<Mutex<ImeShared>> = OnceLock::new();

fn state() -> &'static Mutex<ImeShared> {
    STATE.get_or_init(|| Mutex::new(ImeShared::default()))
}

fn utf16_len(text: &str) -> usize {
    text.encode_utf16().count()
}

fn byte_for_utf16(text: &str, target: usize, round_up: bool) -> usize {
    let mut seen = 0;
    for (byte_idx, ch) in text.char_indices() {
        let width = ch.len_utf16();
        if target <= seen {
            return byte_idx;
        }
        if target < seen + width {
            return if round_up {
                byte_idx + ch.len_utf8()
            } else {
                byte_idx
            };
        }
        seen += width;
    }
    text.len()
}

fn sanitize_text(raw: &str, multiline: bool, limit: usize, existing: &str, replacing_chars: usize) -> String {
    let mut clean: String = raw
        .chars()
        .filter(|&c| c != '\r' && (c != '\n' || multiline))
        .collect();
    if limit > 0 {
        let current = existing.chars().count();
        let room = limit.saturating_sub(current.saturating_sub(replacing_chars));
        if clean.chars().count() > room {
            clean = clean.chars().take(room).collect();
        }
    }
    clean
}

fn apply_shadow_commit(shared: &mut ImeShared, raw: &str, cursor: i32) {
    let (start_u16, end_u16) = if shared.comp_start >= 0 && shared.comp_end >= shared.comp_start {
        (shared.comp_start as usize, shared.comp_end as usize)
    } else {
        (shared.sel_start.min(shared.sel_end), shared.sel_start.max(shared.sel_end))
    };
    let start_b = byte_for_utf16(&shared.text, start_u16, false);
    let end_b = byte_for_utf16(&shared.text, end_u16, true).max(start_b);
    let replacing_chars = shared.text[start_b..end_b].chars().count();
    let multiline = (shared.flags & 1) != 0;
    let insert = sanitize_text(raw, multiline, shared.limit, &shared.text, replacing_chars);
    let insert_u16 = utf16_len(&insert);
    let start_actual_u16 = utf16_len(&shared.text[..start_b]);
    shared.text.replace_range(start_b..end_b, &insert);
    shared.comp_start = -1;
    shared.comp_end = -1;
    let total_u16 = utf16_len(&shared.text);
    let end_actual_u16 = start_actual_u16 + insert_u16;
    let pos = if cursor > 0 {
        end_actual_u16.saturating_add((cursor - 1) as usize).min(total_u16)
    } else {
        start_actual_u16.saturating_sub((-cursor) as usize)
    };
    let aligned_b = byte_for_utf16(&shared.text, pos, cursor > 1);
    let aligned_u16 = utf16_len(&shared.text[..aligned_b]);
    shared.sel_start = aligned_u16;
    shared.sel_end = aligned_u16;
}

extern "system" fn native_commit_text<'local>(
    mut env: EnvUnowned<'local>,
    _class: JClass<'local>,
    session: jlong,
    text: JString<'local>,
    cursor: jint,
) -> jboolean {
    let outcome = env.with_env(|_env| -> jni::errors::Result<bool> {
        let value = text.to_string();
        let waker = {
            let mut shared = state().lock().unwrap();
            let sid = session.max(0) as u64;
            if sid == 0 || sid != shared.active_session {
                shared.stale_rejected += 1;
                return Ok(false);
            }
            shared.edit_seq += 1;
            let seq = shared.edit_seq;
            apply_shadow_commit(&mut shared, &value, cursor);
            shared.queue.push_back(ImeCommand::Commit {
                session: sid,
                text: value,
                cursor,
                seq,
                at: Instant::now(),
            });
            shared.waker.clone()
        };
        if let Some(waker) = waker {
            waker.wake();
        }
        Ok(true)
    });
    match outcome.into_outcome() {
        jni::Outcome::Ok(true) => true,
        _ => false,
    }
}

extern "system" fn native_query_text<'local>(
    mut env: EnvUnowned<'local>,
    _class: JClass<'local>,
    session: jlong,
    kind: jint,
    arg1: jint,
    _arg2: jint,
) -> JString<'local> {
    let outcome = env.with_env(|env| -> jni::errors::Result<JString<'local>> {
        let result = {
            let shared = state().lock().unwrap();
            let sid = session.max(0) as u64;
            if sid == 0 || sid != shared.active_session {
                None
            } else {
                let lo = shared.sel_start.min(shared.sel_end);
                let hi = shared.sel_start.max(shared.sel_end);
                let lo_b = byte_for_utf16(&shared.text, lo, false);
                let hi_b = byte_for_utf16(&shared.text, hi, true).max(lo_b);
                let slice = match kind {
                    0 => {
                        let n = arg1.max(0) as usize;
                        let from = byte_for_utf16(&shared.text, lo.saturating_sub(n), true).min(lo_b);
                        shared.text[from..lo_b].to_owned()
                    }
                    1 => {
                        let n = arg1.max(0) as usize;
                        let to = byte_for_utf16(&shared.text, hi.saturating_add(n), false).max(hi_b);
                        shared.text[hi_b..to].to_owned()
                    }
                    2 => shared.text[lo_b..hi_b].to_owned(),
                    _ => shared.text.clone(),
                };
                Some(slice)
            }
        };
        match result {
            Some(s) => env.new_string(s),
            None => Ok(JString::null()),
        }
    });
    match outcome.into_outcome() {
        jni::Outcome::Ok(s) => s,
        _ => JString::null(),
    }
}

extern "system" fn native_query_state<'local>(
    mut env: EnvUnowned<'local>,
    _class: JClass<'local>,
    session: jlong,
) -> JIntArray<'local> {
    let outcome = env.with_env(|env| -> jni::errors::Result<JIntArray<'local>> {
        let values = {
            let shared = state().lock().unwrap();
            let sid = session.max(0) as u64;
            if sid == 0 || sid != shared.active_session {
                [0, 0, 0, -1, -1, 0]
            } else {
                [
                    1,
                    shared.sel_start as jint,
                    shared.sel_end as jint,
                    shared.comp_start,
                    shared.comp_end,
                    utf16_len(&shared.text) as jint,
                ]
            }
        };
        let arr = env.new_int_array(values.len())?;
        arr.set_region(env, 0, &values)?;
        Ok(arr)
    });
    match outcome.into_outcome() {
        jni::Outcome::Ok(a) => a,
        _ => JIntArray::null(),
    }
}

extern "system" fn native_metrics<'local>(
    mut env: EnvUnowned<'local>,
    _class: JClass<'local>,
) -> JLongArray<'local> {
    let outcome = env.with_env(|env| -> jni::errors::Result<JLongArray<'local>> {
        let values = {
            let shared = state().lock().unwrap();
            [
                shared.active_session as jlong,
                shared.edit_seq as jlong,
                shared.presented_seq as jlong,
                shared.last_edit_us as jlong,
                shared.stale_rejected as jlong,
            ]
        };
        let arr = env.new_long_array(values.len())?;
        arr.set_region(env, 0, &values)?;
        Ok(arr)
    });
    match outcome.into_outcome() {
        jni::Outcome::Ok(a) => a,
        _ => JLongArray::null(),
    }
}

pub fn init(app: &AndroidApp) {
    let waker = app.create_waker();
    {
        let mut shared = state().lock().unwrap();
        shared.waker = Some(waker);
    }
    let Ok(vm) = JavaVM::singleton() else {
        log::error!("JavaVM singleton unavailable");
        return;
    };
    let raw_activity = app.activity_as_ptr();
    let res = vm.attach_current_thread(|env| -> jni::errors::Result<()> {
        let local = unsafe { JObject::from_raw(env, raw_activity.cast()) };
        let global = env.new_global_ref(&local)?;
        let class = env.get_object_class(&local)?;
        let methods = unsafe {
            [
                NativeMethod::from_raw_parts(
                    jni_str!("nativeCommitText"),
                    jni_str!("(JLjava/lang/String;I)Z"),
                    native_commit_text as *mut c_void,
                ),
                NativeMethod::from_raw_parts(
                    jni_str!("nativeQueryText"),
                    jni_str!("(JIII)Ljava/lang/String;"),
                    native_query_text as *mut c_void,
                ),
                NativeMethod::from_raw_parts(
                    jni_str!("nativeQueryState"),
                    jni_str!("(J)[I"),
                    native_query_state as *mut c_void,
                ),
                NativeMethod::from_raw_parts(
                    jni_str!("nativeMetrics"),
                    jni_str!("()[J"),
                    native_metrics as *mut c_void,
                ),
            ]
        };
        unsafe { env.register_native_methods(&class, &methods)? };
        state().lock().unwrap().activity = Some(Arc::new(global));
        Ok(())
    });
    if let Err(err) = res {
        log::error!("IME init failed: {err:?}");
    }
}

pub fn drain() -> Vec<ImeCommand> {
    let mut shared = state().lock().unwrap();
    shared.queue.drain(..).collect()
}

pub fn record_presented(seq: u64, edit_us: u64) {
    let mut shared = state().lock().unwrap();
    if seq > shared.presented_seq {
        shared.presented_seq = seq;
    }
    shared.last_edit_us = edit_us;
}

fn push_to_java(
    session: u64,
    flags: u32,
    text: &str,
    sel_start: i32,
    sel_end: i32,
    comp_start: i32,
    comp_end: i32,
    restart_input: bool,
) {
    let activity = { state().lock().unwrap().activity.clone() };
    let (Ok(vm), Some(activity)) = (JavaVM::singleton(), activity) else {
        return;
    };
    let res = vm.attach_current_thread(|env| -> jni::errors::Result<()> {
        let jtext = env.new_string(text)?;
        let args = [
            JValue::Long(session as jlong),
            JValue::Int(flags as jint),
            JValue::Object(&jtext),
            JValue::Int(sel_start),
            JValue::Int(sel_end),
            JValue::Int(comp_start),
            JValue::Int(comp_end),
            JValue::Bool(restart_input),
        ];
        env.call_method(
            activity.as_ref().as_ref(),
            jni_str!("syncImeSession"),
            jni_sig!("(JILjava/lang/String;IIIIZ)V"),
            &args,
        )?;
        Ok(())
    });
    if let Err(err) = res {
        log::warn!("syncImeSession failed: {err:?}");
    }
}

#[ffi_export]
pub fn loom_android_ime_state(
    session: u64,
    flags: u32,
    limit: i32,
    text: char_p::Ref<'_>,
    sel_start: i32,
    sel_end: i32,
    comp_start: i32,
    comp_end: i32,
    ack_seq: u64,
    restart: bool,
) {
    let text_str = text.to_str();
    let should_push = {
        let mut shared = state().lock().unwrap();
        let session_changed = session != shared.active_session;
        if session_changed || ack_seq >= shared.edit_seq {
            if session_changed {
                shared.queue.clear();
                shared.edit_seq = 0;
            }
            shared.active_session = session;
            shared.flags = flags;
            shared.limit = limit.max(0) as usize;
            shared.text.clear();
            shared.text.push_str(text_str);
            shared.sel_start = sel_start.max(0) as usize;
            shared.sel_end = sel_end.max(0) as usize;
            shared.comp_start = comp_start;
            shared.comp_end = comp_end;
            true
        } else {
            false
        }
    };
    if should_push {
        push_to_java(
            session,
            flags,
            text_str,
            sel_start,
            sel_end,
            comp_start,
            comp_end,
            restart,
        );
    }
}
